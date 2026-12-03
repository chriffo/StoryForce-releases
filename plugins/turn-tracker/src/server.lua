-- Turn Tracker: the server half. One turn order per server: players, NPCs and fictional
-- entries ("things", e.g. "Console"; the code calls them notes), run by directors. Everything here reaches players who
-- never installed the package: the entries are ACTOR handles, the head tags are actor.tag,
-- the HUD list and the "Your turn" line are ui.notify, and every director action is the slash
-- command /turn (command.server). A director who installed the package also gets a panel
-- (client.lua) that sends the same command lines as messages; both run through run_command.
--
-- Rules this script keeps (sfp_runtime.h, PLUGIN POWERS and DIRECTOR SET):
--   * every argument handed to a host call is built here from constants, from what the host
--     itself handed us, or from typed text passed through dtext(): a malformed argument RAISES
--     and would fail the plugin for everyone;
--   * a refusal comes back as false / nil plus a reason word and has no side effect;
--   * per event at most 64 host calls (SFP_SERVER_CALL_LIMIT), 40 tag puts, 48 announce +
--     list_show calls (SFP_NOTIFY_EVENT_CALLS), 8 tells. The script counts its own calls (`used`,
--     and `notes` for the notify pair) and stops at LIMIT / NOTE_LIMIT, leaving the rest queued:
--     head tags are derived state (each entry remembers what its tag shows and only a changed
--     one is put again), HUD lists carry a version (a viewer whose list is older gets a new
--     one), announcements, tag clears, list hides and panel pushes are queues. Every event
--     ends with flush(), and the once-a-second tick flushes what is left.
--   * director-gated: every verb that changes anything checks sf.actor_can(acting, "scene")
--     itself, and answers the typist politely when refused. A trigger box (cue) needs no
--     director: next, back, start and clear only use tag and notify calls. The one exception is
--     /turn done: the player whose turn it is may end it when a director has allowed that
--     (/turn passing on).

local MAGIC="TT1"           -- first line of every panel message, both directions
local MAX=24                -- entries in the order
local LIMIT=58              -- host calls this script allows itself per event (of 64)
local TAG_LIMIT=36          -- tag puts per event (of SFP_TAG_EVENT_CALLS 40)
local NOTE_LIMIT=44         -- announce + list_show calls per event (of SFP_NOTIFY_EVENT_CALLS 48)
local TELL_LIMIT=4          -- tells per event (the host rates 4 a second per player)
local ROWS=12               -- SFP_LIST_ROWS
local AIM=2048              -- sf.actor_aim / actors_near range (SFP_ACTOR_RANGE_MAX)
local SWEEP=4               -- entries the tick checks for a stale handle (and as many list viewers)
local TAG_RETRY=30          -- ticks between two tries after the host said tags are off ("unavailable")
local PANEL_RATE=8          -- panel messages one peer may send a second
local WATCHERS=6            -- director panels kept up to date
local NEAR_P,NEAR_N=16,12   -- players / NPCs near a director that the ADD tab lists
local NEAR_EVERY=2          -- ticks between two looks around for one director on the ADD tab
local NEAR_TICK=2           -- ADD tabs refreshed in one tick
local NEAR_INFO=3           -- names the tick may look up (sf.actor_info) for one ADD tab
local NAMES_MAX=200         -- names remembered for handles before the memory starts again

-- ---------------------------------------------------------------- state
local order={}              -- {kind="player"|"npc"|"note", uid=, actor=, name=, spot=, shown=, failed=}
local cur=0                 -- the entry whose turn it is (0 = empty order); the order loops
local uids=0                -- the last entry id handed out (the panel follows an entry by it)
local passing=false         -- the player whose turn it is may end it (/turn done)
local now_tick,turn_tick=0,0 -- ticks since load; the tick the current turn started on
local directors={}          -- actor -> true: directors who have touched the tracker (they see the list)
local viewers={}            -- actor -> list version it has shown (-1 = none yet)
local listver=0
local hides={}              -- actor -> true: a list to hide
local clears={}             -- tag targets whose tag must go (actors of removed entries)
local spotclears={}         -- spots to release
local announces={}          -- {actor, text, opts}
local watchers={}           -- peer -> {actor=, tab=, near=<last near message>, at=<tick>}: director panels
local names={}              -- actor handle -> name, from the roster and actor_info (the ADD tab)
local namecount=0
local nearturn=nil          -- the ADD tab the tick looked at last (round robin)
local watchcount=0
local statepush=false       -- the panels' copy of the order is old
local sent={}               -- peer -> messages this second
local sweep_at=1
local tags_cleared_all=false -- one sf.tag_clear() for every tag of this plugin is due
local icon_ok,art_ok,sound_ok,tags_ok=true,true,true,true
local tags_wait=0           -- ticks since the host last said tags are off
local state_message         -- defined with the panel wire below

-- per event
local used,tagsused,tellsused,notes=0,0,0,0
local function begin() used,tagsused,tellsused,notes=0,0,0,0 end
local function room(n) return used+(n or 1)<=LIMIT end
local function noteroom(n) return notes+(n or 1)<=NOTE_LIMIT end
local function hc(f,...) used=used+1;return f(...) end

-- ---------------------------------------------------------------- text
-- A canonical decimal 0..max (no sign, no leading zero), else nil.
local function uint(s,max)
    if type(s)~="string" or #s<1 or #s>6 then return nil end
    if #s>1 and string.byte(s,1)==48 then return nil end
    local n=0
    for i=1,#s do
        local b=string.byte(s,i)
        if b<48 or b>57 then return nil end
        n=n*10+(b-48)
    end
    if n>max then return nil end
    return n
end
local function trim(s)
    if type(s)~="string" then return "" end
    local a,b=1,#s
    while a<=b and string.byte(s,a)==32 do a=a+1 end
    while b>=a and string.byte(s,b)==32 do b=b-1 end
    return string.sub(s,a,b)
end
-- DIRECTOR TEXT (and ABILITY TEXT, which it implies): printable ASCII without ^ " \ ; % |,
-- no space at either end, 1..max bytes; nil when nothing is left. sf.clean drops | ^ and
-- control bytes and collapses spaces; the other four are dropped here.
local DROP={[34]=true,[92]=true,[59]=true,[37]=true}
local function dtext(s,max)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,96)
    local keep,a={},1
    for i=1,#t do
        if DROP[string.byte(t,i)] then
            if i>a then keep[#keep+1]=string.sub(t,a,i-1) end
            a=i+1
        end
    end
    if a<=#t then keep[#keep+1]=string.sub(t,a) end
    t=sf.clean(table.concat(keep," "),max)
    if t=="" then return nil end
    return t
end
-- the shape of an actor handle (sfp_runtime.h SFP_ValidActor): checked before a typed or
-- received one is compared with anything; it is never handed to a host call unless the host
-- gave it to us first (the roster)
local function actor_shape(s)
    if type(s)~="string" or #s<4 or #s>24 or string.byte(s,1)~=97 then return false end
    local i=2
    while i<=#s and string.byte(s,i)>=48 and string.byte(s,i)<=57 do i=i+1 end
    if i==2 or i>6 or string.byte(s,i)~=95 or (i>3 and string.byte(s,2)==48) then return false end
    if #s-i<1 or #s-i>16 then return false end
    for j=i+1,#s do
        local b=string.byte(s,j)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57)) then return false end
    end
    return true
end
-- needle inside hay (both lower case), without string.find
local function contains(hay,needle)
    local m=#needle
    for i=1,#hay-m+1 do if string.sub(hay,i,i+m-1)==needle then return true end end
    return false
end

-- ---------------------------------------------------------------- the order
local function count() return #order end
local function find_actor(a)
    for i,e in ipairs(order) do if e.actor==a then return i end end
    return nil
end
-- head label of entry i: "" for the current one (the icon), else how many turns away
local function place(i)
    local n=#order
    return (i-cur)%n
end
local function tag_key(i)
    local p=place(i)
    if p==0 then return "now" end
    return ""..p
end
-- the order changed in a way every viewer's HUD list shows
local function changed()
    listver=listver+1
    statepush=true
    -- who sees the list: every player in the order and every director who touched it
    local want={}
    if #order>0 then
        for _,e in ipairs(order) do if e.kind=="player" then want[e.actor]=true end end
        for a in pairs(directors) do want[a]=true end
    end
    for a in pairs(viewers) do
        if not want[a] then viewers[a]=nil;hides[a]=true end
    end
    for a in pairs(want) do
        if viewers[a]==nil then viewers[a]=-1;hides[a]=nil end
    end
end
-- a new turn: tell the player whose turn it is (and who comes after them), and quietly the one
-- after them. Names are dtext()ed when an entry is made, so the line is DIRECTOR TEXT: at most
-- 10 + 28 + 9 bytes of the 80.
local function turn_started()
    local n=#order
    turn_tick=now_tick
    -- 0.4.2: a new turn is the only news: lines of an earlier turn still waiting (the host refused
    -- them "rate", see flush) would now name the wrong turn, so they go
    announces={}
    if n==0 then return end
    local e=order[cur]
    local x=n>1 and order[cur%n+1] or nil
    if e.kind=="player" then
        local line="Your turn."
        if x and x~=e then line=line.." "..x.name.." is next." end
        announces[#announces+1]={e.actor,line,"tone=accent secs=4",true}
    end
    if x and x.kind=="player" and x.actor~=e.actor then announces[#announces+1]={x.actor,"You are next","tone=muted secs=3"} end
end
local function drop_target(e)
    if e.spot then spotclears[#spotclears+1]=e.spot;e.spot=nil
    elseif e.actor and e.shown then clears[#clears+1]=e.actor end
    e.shown=nil
end
-- remove entry i; keeps the turn sensible: the next entry inherits a removed current turn, and
-- when the removed current one was last, the turn wraps to entry 1 (as `next`)
local function remove_at(i)
    local e=table.remove(order,i)
    drop_target(e)
    local n=#order
    if n==0 then cur=0
    elseif i<cur then cur=cur-1
    elseif i==cur then
        if cur>n then cur=1 end
        turn_started()
    end
    changed()
    return e
end
local function add_entry(e)
    uids=uids+1;e.uid=uids
    order[#order+1]=e
    if cur==0 then cur=1 end
    changed()
    return #order
end
local function clear_all()
    for _,e in ipairs(order) do drop_target(e) end
    order={};cur=0
    announces={}                -- 0.4.2: no turn is left for a waiting line to announce
    clears={};tags_cleared_all=true
    changed()
end
-- move entry i to place j; the current turn stays with the same entry
local function move(i,j)
    local current=order[cur]
    local e=table.remove(order,i)
    table.insert(order,j,e)
    for k,x in ipairs(order) do if x==current then cur=k end end
    changed()
end

-- ---------------------------------------------------------------- the HUD list
-- a place as the heads, the HUD list and the window all write it: NOW, NEXT, then 2, 3, ...
local function label(p) return p==0 and "NOW" or p==1 and "NEXT" or ""..p end
-- One viewer's list: the order FROM NOW (the current turn is always the top row, then NEXT, 2,
-- 3, ... as the window shows it; the first ROWS of a longer order), each
-- row labelled like the heads, the viewer's own row marked "(you)". The player whose turn it
-- is, while players may end their own turn, gets the command as the title.
local function list_rows(viewer)
    local n=#order
    local rows,first,mark={},cur,1
    local shown=math.min(n,ROWS)
    for k=0,shown-1 do
        local i=(first-1+k)%n+1
        local e=order[i]
        local row=label(place(i)).." "..e.name
        if e.actor and e.actor==viewer then row=sf.clean(row,26).." (you)" end
        rows[#rows+1]=sf.clean(row,32)
    end
    local title
    if passing and order[cur].actor==viewer then title="Your turn: /turn done"
    elseif n>ROWS then title="Turn order - "..n
    else title="Turn order" end
    return title,rows,mark
end

-- ---------------------------------------------------------------- flush: the queued work
local function remove_actor_entry(a)
    local i=find_actor(a)
    if i then remove_at(i) end
end
local function put_tag(i)
    local e=order[i]
    local key=tag_key(i)
    local target=e.spot or e.actor
    local ok,why
    tagsused=tagsused+1
    if key=="now" then
        -- the host's arrow icon with this package's own marker over it for viewers who have
        -- the package; "unknown" (the host has no arrow, or no atlas) steps down to text
        if icon_ok then
            ok,why=hc(sf.tag_put,target,"","tone=accent icon=arrow art=turn_now")
            if not ok and why=="unknown" then icon_ok=false;return put_tag(i) end
        elseif art_ok then
            ok,why=hc(sf.tag_put,target,"NOW","tone=accent art=turn_now")
            if not ok and why=="unknown" then art_ok=false;return put_tag(i) end
        else
            ok,why=hc(sf.tag_put,target,"NOW","tone=accent")
        end
    else
        ok,why=hc(sf.tag_put,target,key=="1" and "NEXT" or key,key=="1" and "tone=plain size=small" or "tone=muted size=small")
    end
    if ok then e.shown=key;e.failed=nil;return end
    if why=="none" then
        if e.spot then e.spot=nil;e.shown=nil;statepush=true   -- the windows stop saying "pinned"
        else return "stale" end
    elseif why=="unavailable" then tags_ok=false;tags_wait=0   -- the tick tries again (TAG_RETRY)
    else e.failed=key end           -- "full" or anything else: not again until its label changes
end
local function flush()
    -- 1. clears first, so a clear never lands on a tag put after it
    if tags_cleared_all and room() then
        hc(sf.tag_clear);tags_cleared_all=false
    end
    while #clears>0 and room() do hc(sf.tag_clear,table.remove(clears)) end
    while #spotclears>0 and room() do hc(sf.spot_clear,table.remove(spotclears)) end
    -- 2. head tags whose label changed (a stale actor is removed: its entry goes)
    if tags_ok and not tags_cleared_all and #clears==0 then
        local stale=nil
        for i=1,#order do
            if not (tags_ok and room() and tagsused<TAG_LIMIT) then break end
            local e=order[i]
            local key=tag_key(i)
            if (e.spot or (e.actor and e.kind~="note")) and e.shown~=key and e.failed~=key then
                if put_tag(i)=="stale" then stale=e.actor;break end
            end
        end
        if stale then remove_actor_entry(stale);return flush() end
    end
    -- 3. announcements (the turn change is the news: they go before the lists)
    --    (announce and list_show share the runtime's notify budget: `notes` counts both)
    --    0.4.2: the host allows one line to a player every SFP_ANNOUNCE_RATE_MS (1.5 s) and answers
    --    "rate" inside it. A player's "You are next" is followed by their "Your turn" as soon as the
    --    turn moves on, often sooner than that, so a refused line stays queued and the tick sends it
    --    (a new turn empties the queue first: turn_started)
    local later={}
    while #announces>0 and room(2) and noteroom(2) do
        local a=table.remove(announces,1)
        notes=notes+1
        local ok,why=hc(sf.announce,a[1],a[2],(a[4] and sound_ok) and (a[3].." sound=turn") or a[3])
        if not ok and why=="unknown" and a[4] and sound_ok then
            sound_ok=false
            notes=notes+1
            ok,why=hc(sf.announce,a[1],a[2],a[3])
        end
        if not ok and why=="rate" then later[#later+1]=a end
    end
    for _,a in ipairs(later) do announces[#announces+1]=a end
    -- 4. the director panels, before the lists: a window acting on an order it has not been sent
    -- yet would act on the old one. Only an offline peer stops being watched; "rate" or "full"
    -- (a lagging client) sends the state again later.
    if statepush and watchcount>0 and room(watchcount) then
        statepush=false
        local msg=state_message()
        for p in pairs(watchers) do
            local ok,why=hc(sf.send_to,p,msg)
            if not ok then
                if why=="offline" then watchers[p]=nil;watchcount=watchcount-1 else statepush=true end
            end
        end
    end
    -- 5. lists: every viewer whose list is older than the order (the rest at the next tick)
    if #order>0 then
        for a,ver in pairs(viewers) do
            if not (room() and noteroom()) then break end
            if ver~=listver then
                local title,rows,mark=list_rows(a)
                notes=notes+1
                local ok,why=hc(sf.list_show,a,title,rows,mark)
                if ok or (why~="rate") then viewers[a]=listver end
                if not ok and why=="none" then
                    viewers[a]=nil;directors[a]=nil
                    if find_actor(a) then remove_actor_entry(a);return flush() end
                end
            end
        end
    end
    for a in pairs(hides) do
        if not room() then break end
        hc(sf.list_hide,a);hides[a]=nil
    end
end

-- The tick's second sweep: viewers and directors who are not entries (the entry sweep checks
-- those). SWEEP handles a tick, each once a pass; a handle the host answers "none" for (the
-- player left; a director who reconnects comes back under a new handle) is forgotten, so the
-- HUD lists never go to the departed and the director set does not grow without end.
local swept={}              -- handles checked in this pass
local function sweep_viewers()
    local k=0
    local function try(a)
        if k>=SWEEP or swept[a] or find_actor(a) or not room() then return end
        swept[a]=true;k=k+1
        local info,why=hc(sf.actor_info,a)
        if not info and why=="none" then viewers[a]=nil;directors[a]=nil;hides[a]=nil end
    end
    for a in pairs(directors) do try(a) end
    for a in pairs(viewers) do try(a) end
    if k==0 then swept={} end   -- the pass is over: the next tick starts another
end

-- ---------------------------------------------------------------- panel wire
-- server -> client, lines joined by "\n":
--   TT1 state <cur> <n> <passing> {<k><pin> <uid> <actor|-> <name>}   k p|n|f, pin and passing 0|1
--   TT1 near {<actor> <k> <name>}                            k p|n; players then NPCs, nearest first
--   TT1 say <tone> <text>                                    muted|bad
-- client -> server: TT1 <a /turn command line>, plus the panel's own `state`, `near`,
-- `watch <turns|add|more|off>`, `moveto <n> <place>`, `earlier <n>`, `later <n>` and
-- `addthing <none|aim|here> <text>`; the window names entries as #<uid> wherever a number goes
state_message=function()
    local f={MAGIC,"state",""..cur,""..#order,passing and "1" or "0"}
    for _,e in ipairs(order) do
        f[#f+1]=(e.kind=="player" and "p" or e.kind=="npc" and "n" or "f")..(e.spot and "1" or "0").." "..e.uid.." "..(e.actor or "-").." "..e.name
    end
    return table.concat(f,"\n")
end
local function kind_letter(kind) return kind=="player" and "p" or "n" end
-- remember a name for a handle (the ADD tab names the people near a director by it)
local function remember(a,name)
    if names[a]==nil then
        if namecount>=NAMES_MAX then names={};namecount=0 end
        namecount=namecount+1
    end
    names[a]=dtext(name,28) or "Someone"
end
-- The players and NPCs near `actor` (what it may perceive: never a hidden player), with names
-- this script knows; up to `info` unknown names are looked up. nil when the actor is not in the
-- world. A row whose name is still unknown is left out (and the message differs once it is known).
local function near_message(actor,info)
    local f={MAGIC,"near"}
    for _,kind in ipairs({"player","npc"}) do
        if not room(2) then return nil end
        local list=hc(sf.actors_near,actor,AIM,kind)
        if not list then return nil end
        local cap=kind=="player" and NEAR_P or NEAR_N
        for k,x in ipairs(list) do
            if k>cap then break end
            if names[x.actor]==nil and info>0 and room(2) then
                info=info-1
                local i=hc(sf.actor_info,x.actor)
                if i then remember(x.actor,i.name) end
            end
            if names[x.actor] then
                f[#f+1]=x.actor.." "..kind_letter(kind).." "..names[x.actor]
            end
        end
    end
    return table.concat(f,"\n")
end

-- ---------------------------------------------------------------- replies
-- ctx = {actor=, peer=<a panel's peer or nil>, typed=<true for /turn>}
local function tell(ctx,text)
    if ctx.peer then
        if room() then hc(sf.send_to,ctx.peer,MAGIC.."\nsay\nmuted\n"..text) end
        return
    end
    if ctx.actor and tellsused<TELL_LIMIT and room() then
        tellsused=tellsused+1
        hc(sf.tell,ctx.actor,text)
    end
end
-- a refusal or problem: the panel shows it as a warning, the console as a line
local function fail(ctx,text)
    if ctx.peer then
        if room() then hc(sf.send_to,ctx.peer,MAGIC.."\nsay\nbad\n"..text) end
        return
    end
    tell(ctx,text)
end
-- a success the console has nowhere else to show (the panel repaints instead)
local function done(ctx,text) if not ctx.peer then tell(ctx,text) end end

-- an entry by its number, or (the window) by #<uid>: a window's copy of the order can be a
-- moment old, and another director may have moved things meanwhile
local function entry_arg(ctx,s,what)
    if type(s)=="string" and string.byte(s,1)==35 then
        local u=uint(string.sub(s,2),999999)
        for i,e in ipairs(order) do if u and e.uid==u then return i end end
        fail(ctx,"That entry is no longer in the order.")
        return nil
    end
    local n=uint(s,MAX)
    if not n or n<1 or n>#order then
        if #order==0 then fail(ctx,"The turn order is empty.")
        else fail(ctx,"Give an entry number from 1 to "..#order.." ("..what..").") end
        return nil
    end
    return n
end
local function label_of(i) return order[i].name end

-- ---------------------------------------------------------------- the verbs
local V={}

-- one or more console lines: the order as it stands
local function order_lines()
    local n=#order
    if n==0 then return {"The turn order is empty. Directors: /turn add, /turn thing, /turn help."} end
    -- at most three lines (with the hint, four tells: the host's rate is 4 a second)
    -- entry NUMBERS (what remove, move, goto and pin take), the turn marked [now] and [next]
    local lines,buf={}, n.." in order:"
    for i=1,n do
        local p=place(i)
        local s=" "..i..". "..order[i].name..(order[i].spot and " (pinned)" or "")..
            (p==0 and " [now]" or (p==1 and n>1) and " [next]" or "")..(i<n and "," or ".")
        if #buf+#s>190 then
            if #lines>=2 then buf=buf.." ...";break end
            lines[#lines+1]=buf;buf=" "..s
        else buf=buf..s end
    end
    lines[#lines+1]=buf
    return lines
end
function V.show(ctx)
    for _,l in ipairs(order_lines()) do tell(ctx,l) end
end
local HELP={
    "/turn add [name | slot | n<npc id> | me] (nothing: who you aim at), addall, thing <text>, remove <n>, clear",
    "/turn next, back, goto <n>, start, shuffle, move <n> <to>, up <n>, down <n>, passing [on | off]",
    "/turn pin <n> [here] (a thing: its tag floats where you aim), unpin <n>",
    "Players: /turn shows the order; /turn done ends your own turn when a director allows it.",
}
function V.help(ctx) for _,l in ipairs(HELP) do tell(ctx,l) end end

-- The roster of `kind` ("any" | "player" | "npc"), every page of it: sf.roster hands back 64 rows
-- at a time (SFP_ROSTER_MAX), players first, so one page can miss NPCs on a busy map. stop(row),
-- when given, ends the read at the first row it accepts; one = the first page only. Returns
-- list, cut (cut: pages were left unread, because this event's host calls ran low or one was
-- asked), or nil after telling why.
local PAGE=64               -- SFP_ROSTER_MAX: sf.roster's next page starts PAGE places on
local PAGE_RESERVE=8        -- host calls kept back for what the verb does with the roster
local function roster(ctx,kind,stop,one)
    local list,from,first={},1,nil
    while true do
        local page,more=hc(sf.roster,kind or "any",from)
        if not page then
            if from>1 then return list,true end
            fail(ctx,more=="denied" and "Only directors can see who is on the server." or "The roster is not available right now.")
            return nil
        end
        -- a host that ignores `from` hands the first page back again: stop rather than loop
        if from>1 and page[1] and page[1].actor==first then return list,true end
        if from==1 and page[1] then first=page[1].actor end
        for _,r in ipairs(page) do
            list[#list+1]=r
            if stop and stop(r) then return list,false end
        end
        if more~=true then return list,false end
        if one then return list,true end
        from=from+PAGE
        if not room(PAGE_RESERVE+1) then return list,true end
    end
end
local function add_actor(ctx,actor,kind,name)
    if #order>=MAX then fail(ctx,"The order is full ("..MAX.." entries).");return end
    local at=find_actor(actor)
    if at then fail(ctx,name.." is already in the order ("..at..").");return end
    local i=add_entry({kind=kind,actor=actor,name=dtext(name,28) or "Someone"})
    done(ctx,"Added "..order[i].name.." as "..i..".")
end
-- /turn add <name | slot | p<slot> | n<npc id> | me | @<actor>>; nothing = the one you aim at
function V.add(ctx,arg)
    if #order>=MAX then fail(ctx,"The order is full ("..MAX.." entries).");return end
    if arg=="" or arg=="me" then
        local a=ctx.actor
        if arg=="" then
            local why
            a,why=hc(sf.actor_aim,ctx.actor,AIM)
            if not a then fail(ctx,"Aim at a player or an NPC, or name one: /turn add <name>.");return end
        end
        local info=hc(sf.actor_info,a)
        if not info then fail(ctx,"That one cannot be added.");return end
        add_actor(ctx,a,info.kind,info.name)
        return
    end
    local want=string.lower(arg)
    local b=string.byte(want,1)
    local num,kind=nil,nil
    if b==64 then                                    -- @actor (the panel's ADD)
        -- the panel lists whoever is near, NPCs past the roster's first page too: ask about the
        -- handle itself rather than look for it in a list
        local h=string.sub(arg,2)
        local info=actor_shape(h) and hc(sf.actor_info,h)
        if info then add_actor(ctx,h,info.kind,info.name);return end
        fail(ctx,"That one is no longer here.");return
    end
    if (b==112 or b==110) and uint(string.sub(want,2),9999) then num=uint(string.sub(want,2),9999);kind=b==112 and "player" or "npc"
    else num=uint(want,9999) end
    if num then
        -- players are never more than a page; an NPC low id is unique, so the read stops at it
        local hit={}
        if kind~="npc" then
            local list=roster(ctx,"player");if not list then return end
            for _,r in ipairs(list) do if r.id==num then hit[#hit+1]=r end end
        end
        local cut=false
        if kind~="player" then
            local list
            list,cut=roster(ctx,"npc",function(r) return r.id==num end)
            if not list then return end
            for _,r in ipairs(list) do if r.id==num then hit[#hit+1]=r end end
        end
        if #hit==1 then add_actor(ctx,hit[1].actor,hit[1].kind,hit[1].name);return end
        if #hit>1 then fail(ctx,"Player slot "..num.." and NPC "..num.." both exist: use p"..num.." or n"..num..".");return end
        if cut then fail(ctx,"There are too many NPCs to look through at once: aim at that one, or try again.");return end
        fail(ctx,"Nobody with number "..num.." is on the server.");return
    end
    local list,cut=roster(ctx,"any")
    if not list then return end
    -- by name: exact, then a unique start, then a unique part
    local exact,starts,parts={}, {}, {}
    for _,r in ipairs(list) do
        local n=string.lower(r.name)
        if n==want then exact[#exact+1]=r
        elseif string.sub(n,1,#want)==want then starts[#starts+1]=r
        elseif contains(n,want) then parts[#parts+1]=r end
    end
    for _,set in ipairs({exact,starts,parts}) do
        if #set==1 then add_actor(ctx,set[1].actor,set[1].kind,set[1].name);return end
        if #set>1 then fail(ctx,#set.." match that name: be more precise, or use the slot or NPC number.");return end
    end
    if cut then fail(ctx,"Nobody matches that name among the first "..#list.." on the server: use the NPC number, or aim at them.");return end
    fail(ctx,"Nobody on the server matches that name.")
end
-- /turn addall: every player in the room with you (hidden players are never listed)
function V.addall(ctx)
    local near=hc(sf.actors_near,ctx.actor,AIM,"player")
    if not near then fail(ctx,"You are not in the world right now.");return end
    local list=roster(ctx,"player")   -- every player: a single page (64 > MAX_CLIENTS)
    if not list then return end
    local names={}
    for _,r in ipairs(list) do names[r.actor]=r.name end
    local added,full=0,false
    for _,x in ipairs(near) do
        if #order>=MAX then full=true;break end
        if not find_actor(x.actor) and names[x.actor] then
            add_entry({kind="player",actor=x.actor,name=dtext(names[x.actor],28) or "Someone"})
            added=added+1
        end
    end
    if added==0 then fail(ctx,full and "The order is full ("..MAX.." entries)." or "Nobody new is near you.")
    else done(ctx,"Added "..added.." player"..(added==1 and "" or "s").." near you"..(full and ": the order is now full." or ".")) end
end
-- /turn thing <text> (or note, its 0.2 name): a fictional entry (a console, a door, the weather)
function V.thing(ctx,arg)
    local name=dtext(arg,24)
    if not name then fail(ctx,"Usage: /turn thing <text>, e.g. /turn thing Console");return end
    if #order>=MAX then fail(ctx,"The order is full ("..MAX.." entries).");return end
    local i=add_entry({kind="note",name=name})
    done(ctx,"Added "..name.." as "..i..". /turn pin "..i.." puts its tag where you aim.")
end
V.note=V.thing
function V.remove(ctx,arg)
    local i=entry_arg(ctx,arg,"remove")
    if not i then return end
    local e=remove_at(i)
    done(ctx,"Removed "..e.name..".")
end
function V.clear(ctx)
    if #order==0 then fail(ctx,"The turn order is already empty.");return end
    clear_all()
    done(ctx,"The turn order is cleared.")
end
local function two(arg)
    local f=sf.split(arg," ",3)
    return f[1] or "",f[2] or ""
end
function V.move(ctx,arg)
    local a,b=two(arg)
    local i=entry_arg(ctx,a,"move <n> <to>")
    if not i then return end
    local j=entry_arg(ctx,b,"move <n> <to>")
    if not j then return end
    if i~=j then move(i,j) end
end
function V.up(ctx,arg)
    local i=entry_arg(ctx,arg,"up")
    if not i then return end
    if i==1 then fail(ctx,label_of(i).." is already first.");return end
    move(i,i-1)
end
function V.down(ctx,arg)
    local i=entry_arg(ctx,arg,"down")
    if not i then return end
    if i==#order then fail(ctx,label_of(i).." is already last.");return end
    move(i,i+1)
end
local function advance(step)
    local n=#order
    if n==0 then return false end
    if step>0 then cur=cur%n+1
    else cur=(cur-2)%n+1 end
    changed();turn_started()
    return true
end
function V.next(ctx) if not advance(1) then fail(ctx,"The turn order is empty.") end end
function V.back(ctx) if not advance(-1) then fail(ctx,"The turn order is empty.") end end
V["goto"]=function(ctx,arg)       -- goto is a Lua keyword
    local i=entry_arg(ctx,arg,"goto")
    if not i then return end
    cur=i;changed();turn_started()
end
function V.start(ctx)
    if #order==0 then fail(ctx,"The turn order is empty.");return end
    cur=1;changed();turn_started()
end
function V.shuffle(ctx)
    local n=#order
    if n<2 then fail(ctx,"Nothing to shuffle.");return end
    for i=n,2,-1 do
        local j=sf.random(i)
        order[i],order[j]=order[j],order[i]
    end
    cur=1;changed();turn_started()
    tell(ctx,"Shuffled: "..order[1].name.." goes first.")   -- the panel too: who goes first is news
end
-- /turn done: the player whose turn it is ends it, when a director allows that (or is that
-- player). A press in the turn's first second is taken for a double press and ignored.
function V.done(ctx)
    if #order==0 then fail(ctx,"The turn order is empty.");return end
    if order[cur].actor~=ctx.actor then fail(ctx,"It is not your turn.");return end
    if not passing and not ctx.dir then fail(ctx,"A director moves the turn on in this scene.");return end
    if now_tick-turn_tick<1 then fail(ctx,"Your turn has only just started.");return end
    advance(1)
    done(ctx,"Your turn is over: "..order[cur].name.."'s turn.")
end
-- /turn passing [on | off]: may the player whose turn it is end it with /turn done
function V.passing(ctx,arg)
    if arg=="" then tell(ctx,passing and "Players can end their own turn (/turn done)." or "Only directors move the turn on.");return end
    if arg~="on" and arg~="off" then fail(ctx,"Usage: /turn passing [on | off]");return end
    if passing==(arg=="on") then return end
    passing=arg=="on"
    changed()     -- the current player's HUD list title says how
    done(ctx,passing and "Players can now end their own turn with /turn done." or "Only directors move the turn on now.")
end
function V.pin(ctx,arg)
    local a,b=two(arg)
    local i=entry_arg(ctx,a,"pin")
    if not i then return end
    local e=order[i]
    if e.kind~="note" then fail(ctx,"Only a thing can be pinned: players and NPCs carry their own tag.");return end
    if b~="" and b~="here" then fail(ctx,"Usage: /turn pin <n> [here]");return end
    local spot,why=hc(sf.spot_pin,b=="here" and "here" or "aim")
    if not spot then
        -- 0.4.2: the host's words (SVC_Spot): unavailable = not in the world, or driving a creature;
        -- denied = hidden (cloaked, nodraw). sf_plugintags, which this used to blame, is gone.
        if why=="none" then fail(ctx,"Aim at the place where its tag should float.")
        elseif why=="full" then fail(ctx,"Too many pinned spots: unpin one first.")
        elseif why=="unavailable" then fail(ctx,"You must be in the world, in your own body, to pin a spot.")
        elseif why=="denied" then fail(ctx,"You cannot pin a spot while you are hidden.")
        else fail(ctx,"You cannot pin a spot right now.") end
        return
    end
    if e.spot then spotclears[#spotclears+1]=e.spot end
    e.spot,e.shown,e.failed=spot,nil,nil
    statepush=true
    done(ctx,e.name.."'s tag is pinned.")
end
function V.unpin(ctx,arg)
    local i=entry_arg(ctx,arg,"unpin")
    if not i then return end
    local e=order[i]
    if not e.spot then fail(ctx,e.name.." is not pinned.");return end
    drop_target(e)
    statepush=true
end

-- ---------------------------------------------------------------- the panel's own requests
local P={}
-- a director's panel, watched from now on (past WATCHERS, one of the others gives way)
local function watch(ctx)
    local w=watchers[ctx.peer]
    if not w then
        if watchcount>=WATCHERS then
            for p in pairs(watchers) do watchers[p]=nil;watchcount=watchcount-1;break end
        end
        w={tab="turns",at=0};watchers[ctx.peer]=w;watchcount=watchcount+1
    end
    w.actor=ctx.actor
    return w
end
-- the director's panel asks for the order: it is pushed to it from now on
function P.state(ctx)
    watch(ctx)
    hc(sf.send_to,ctx.peer,state_message())
end
-- watch <turns|add|more>: the tab the panel shows (only the ADD tab is sent who is near);
-- watch off: the window closed, nothing more is pushed to it until it asks for the state again
function P.watch(ctx,arg)
    if arg=="off" then
        if watchers[ctx.peer] then watchers[ctx.peer]=nil;watchcount=watchcount-1 end
        return
    end
    if arg~="turns" and arg~="add" and arg~="more" then return end
    watch(ctx).tab=arg
end
-- near: the ADD tab opened. The roster names everyone (this event has an acting director), then
-- the players and NPCs near the director go to the panel, and again from the tick while they change.
function P.near(ctx)
    local w=watch(ctx)
    w.tab="add"
    local list=roster(ctx,"any",nil,true);if not list then return end   -- one page: near_message names the rest
    for _,r in ipairs(list) do remember(r.actor,r.name) end
    local msg=near_message(ctx.actor,0)
    if not msg then fail(ctx,"You are not in the world right now.");return end
    w.near,w.at=msg,now_tick
    if room() then hc(sf.send_to,ctx.peer,msg) end
end
-- moveto <n> <place>: move entry n so its turn comes <place> turns from now (1 = next). The
-- current entry stays where it is. Of the positions in the list that do that, the one that keeps
-- the same entry first (the order still starts where it did) is taken.
local function moveto(ctx,i,p)
    local n=#order
    if i==cur then fail(ctx,order[i].name.."'s turn is now: make it someone else's turn first.");return end
    if not p or p<1 or p>n-1 then fail(ctx,"Give a place from 1 to "..(n-1).." (1 is next).");return end
    if place(i)==p then return end
    local e,current,first=order[i],order[cur],order[1]
    local pick=nil
    for j=1,n do
        local t={}
        for k,x in ipairs(order) do if k~=i then t[#t+1]=x end end
        table.insert(t,j,e)
        local c,at
        for k,x in ipairs(t) do
            if x==current then c=k end
            if x==e then at=k end
        end
        if (at-c)%n==p then
            if not pick then pick=j end
            if t[1]==first then pick=j;break end
        end
    end
    if pick then move(i,pick) end
end
function P.moveto(ctx,arg)
    local a,b=two(arg)
    local i=entry_arg(ctx,a,"moveto")
    if i then moveto(ctx,i,uint(b,MAX)) end
end
-- earlier / later #<uid>: one place earlier or later in the turns to come, counted from the
-- current turn as the server has it (the window's UP and DOWN)
function P.earlier(ctx,arg)
    local i=entry_arg(ctx,arg,"earlier")
    if i and place(i)>=2 then moveto(ctx,i,place(i)-1) end
end
function P.later(ctx,arg)
    local i=entry_arg(ctx,arg,"later")
    if i and place(i)>=1 and place(i)<#order-1 then moveto(ctx,i,place(i)+1) end
end
-- addthing <none|aim|here> <text>: a thing, pinned where the director aims or stands at once
function P.addthing(ctx,arg)
    local f=sf.split(arg," ",2)
    local mode,text=f[1],f[2] or ""
    if mode~="none" and mode~="aim" and mode~="here" then return end
    local before=#order
    V.thing(ctx,text)
    if #order==before+1 and mode~="none" then V.pin(ctx,#order..(mode=="here" and " here" or "")) end
end

-- ---------------------------------------------------------------- dispatch
-- verbs open to everyone (read-only); every other one is a director's
local OPEN={show=true,help=true,done=true}
local function run_command(ctx,line)
    local f=sf.split(trim(line)," ",2)
    local verb=string.lower(f[1] or "")
    local rest=trim(f[2] or "")
    if verb=="" or verb=="list" then verb="show" end
    local h=V[verb] or (ctx.peer and P[verb])
    if not h then
        if ctx.peer then return end
        tell(ctx,"Unknown: /turn "..(dtext(verb,16) or "?")..". /turn help lists the commands.")
        return
    end
    local can=hc(sf.actor_can,ctx.actor,"scene")
    ctx.dir=can and true or false
    if not OPEN[verb] then
        if not can then
            if ctx.peer then
                if watchers[ctx.peer] then watchers[ctx.peer]=nil;watchcount=watchcount-1 end
                fail(ctx,"Only directors can run the turn order.")
            else fail(ctx,"Only directors can change the turn order. /turn shows it.") end
            return
        end
        -- a director who touched it sees the HUD list from now on
        if not directors[ctx.actor] then
            directors[ctx.actor]=true
            if #order>0 and viewers[ctx.actor]==nil then viewers[ctx.actor]=-1;hides[ctx.actor]=nil end
        end
    end
    h(ctx,rest)
    if verb=="show" and ctx.typed and ctx.dir then tell(ctx,"/turn help lists the commands.") end
end

-- The tick's look around for the ADD tabs: at most NEAR_TICK panels a tick, each one at most
-- every NEAR_EVERY ticks, round robin, after everything else the tick had to do (what is left
-- of the call budget). A panel is sent the list only when it differs from the one it has.
local function near_tick()
    local k=0
    local start=nearturn
    if start~=nil and not watchers[start] then start=nil end
    local p=next(watchers,start)
    local seen=0
    while seen<watchcount and k<NEAR_TICK and room(4) do
        if p==nil then p=next(watchers) end
        if p==nil then break end
        seen=seen+1
        local w=watchers[p]
        if w.tab=="add" and w.actor and now_tick-w.at>=NEAR_EVERY then
            k=k+1
            w.at=now_tick
            local msg=near_message(w.actor,NEAR_INFO)
            if msg and msg~=w.near and room() then
                w.near=msg
                local ok,why=hc(sf.send_to,p,msg)
                if not ok then
                    if why=="offline" then watchers[p]=nil;watchcount=watchcount-1 else w.near=nil end   -- again next time
                end
            end
        end
        nearturn=p
        p=next(watchers,p)
    end
end

-- ---------------------------------------------------------------- load
sf.command_define("turn","[add|thing|next|back|done|goto|move|remove|clear|help ...]","Run the scene's turn order (directors); /turn shows it")

return {
    -- /turn ... typed by anyone: the acting actor is the typist
    command=function(actor,detail)
        begin()
        local f=sf.split(detail," ",2)
        if f[1]~="turn" then return end
        run_command({actor=actor,typed=true},f[2] or "")
        flush()
    end,
    -- the director's panel: "TT1\n<the same command line>"; the acting actor is the sender
    message=function(peer,payload)
        begin()
        local n=(sent[peer] or 0)+1
        sent[peer]=n
        if n>PANEL_RATE then return end
        local f=sf.split(payload,"\n",3)
        if #f~=2 or f[1]~=MAGIC or #f[2]>200 then return end
        local actor=hc(sf.acting)
        if not actor then return end
        run_command({actor=actor,peer=peer},f[2])
        flush()
    end,
    connect=function(peer,name) sent[peer]=0 end,
    disconnect=function(peer)
        if watchers[peer] then watchers[peer]=nil;watchcount=watchcount-1 end
        sent[peer]=nil
    end,
    -- a trigger box ran `plugin turn_tracker <word>`: no acting actor, no director needed
    cue=function(actor,word)
        begin()
        if word=="next" then advance(1)
        elseif word=="back" then advance(-1)
        elseif word=="start" then if #order>0 then cur=1;changed();turn_started() end
        elseif word=="clear" then if #order>0 then clear_all() end end
        flush()
    end,
    -- once a second: drop participants whose handle went stale (they left, the NPC is gone),
    -- then finish what the last events left queued
    tick=function()
        begin()
        sent={}
        now_tick=now_tick+1
        local n=#order
        if n>0 then
            local stale=nil
            for k=1,math.min(n,SWEEP) do
                local i=(sweep_at+k-2)%n+1
                local e=order[i]
                if e.actor then
                    local info,why=hc(sf.actor_info,e.actor)
                    if not info and why=="none" then stale=e.actor;break end
                end
            end
            sweep_at=(sweep_at+SWEEP-1)%n+1
            if stale then remove_actor_entry(stale) end
        end
        sweep_viewers()
        -- the host said tags are "unavailable": try again now and then; every head is
        -- put afresh, since the host dropped them all when it turned them off
        if not tags_ok then
            tags_wait=tags_wait+1
            if tags_wait>=TAG_RETRY then
                tags_ok=true;tags_wait=0
                for _,e in ipairs(order) do e.shown=nil;e.failed=nil end
            end
        end
        flush()
        near_tick()
    end,
    shutdown=function() order={};watchers={};watchcount=0 end,
}
