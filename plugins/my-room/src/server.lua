-- My Room: the server half, and the whole authority. Character-owned private rooms in the Home
-- Map's room area, each with a name, an admission status, session invitations, permanent room
-- admins, ownership transfer and a default room: StoryForce's native player rooms, rebuilt on
-- the instance set (sfp_runtime.h, THE INSTANCE SET). The host keeps AREAS and INSTANCES and
-- who is in which; every rule about people is here.
--
-- Everything works on ACTOR handles, so players who installed nothing are served: typed /room
-- commands, the host's Use prompt at a doorway (link_use) and its choice list (sf.ask). A player
-- with the client half also gets the window (client.lua); its requests are messages that run
-- through the same handlers (H) as the typed commands, with the record version as the token.
--
-- Every rule keys on the CHARACTER (sf.actor_key(actor).character). Session state (invitations,
-- transfer offers, admissions) lives in this VM, bound to an actor handle and an identity EP
-- (this VM's own count, renewed whenever the host's login epoch, account or character changes),
-- and is lost with the VM as it was lost on a map change. The host replays actor_identity for
-- everyone logged in when the VM starts, so a reload learns who is here.
-- Records (sf.data scope "server", storage.server) are written only by this VM, so its caches
-- stay true without reading again:
--   room     id = the instance id; a = owner character; n = status (0 open, 1 invite, 2 locked);
--            m = area; data "R1\n<owner version>\n<name>"; version = the metadata version
--   admin    a = character; n = room; m = area: one row per membership, looked up before insert
--            (safe without a unique key: one VM is the only writer and runs one event at a time,
--            so nothing can come between the look-up and the write)
--   default  id = the character; a = character; n = room; m = area
--   audit    n = room; a = outgoing; b = incoming; data "<keep 0|1> <account> <epoch>"
-- A row is the key "<kind>.<id, ten digits>", a b n m its tags, data its value (a string): the
-- layout the host upgraded 0.1.0's storage.records rows to (see "the records, on sf.data").
-- Budgets: the runtime fails the VM past 64 host calls, 48 data reads, 8 data writes or 8 tells
-- in one event, so every host call goes through hc / rd / wr, which stop short of them.

local MAGIC="MR1"
local OPEN,INVITE,LOCKED=0,1,2
local STATUS={[0]="Open","Invite","Locked"}
local ROLE={[0]="Guest","Admin","Owner"}
local WORD={open=0,invite=1,locked=2}
-- rows a page follow the player's own sf_resultsperpage (sf.page_size), capped by what one reply
-- can carry: a typed list is one sf.tell_lines of 16 lines (title, column header and footer
-- leave 13; the members list's invitation line leaves 12), the window's room list one message
-- of 2048 bytes (12 rows of up to 156 bytes), its people and admin columns 8 rows of its layout
local TCAP,MCAP,WCAP,SCAP=13,12,12,8
local IDMAX=2147483646
local NAME_MAX=63
local OFFER_SECS=60
local INVITES=128
local HOLD="Transfer this character's rooms first"
-- of the runtime's 64 calls, 48 data reads, 8 data writes, 8 tells; reads stay well under 48 so a
-- cold cache on a large database also stays inside the server's 50 ms per event
local CALLS,READS,WRITES,TELLS,NOTES=60,36,7,7,6
local PEER_RATE=20          -- window messages one player may send a second (the host's burst)
local ROOM_CACHE=3000
local AIM=2048

local M={
    auth="Select your own character on the Home Map to use rooms.",
    noarea="Rooms are not available on this map.",
    notready="Complete the room bounds and at least one doorway pair.",
    badid="Choose a valid room ID.",
    gone="This room no longer exists.",
    stale="This room changed; the room panel has been refreshed.",
    access="You do not have access to this room.",
    old="Room entry requires the current StoryForce engine and client.",
    dead="Join the world and recover before entering a room.",
    busy="Return your saber, body, vehicle or possessed actor before entering a room.",
    template="This room template is unavailable on this Home Map.",
    arrival="The room arrival is blocked.",
    load="Room contents could not be loaded.",
    exit="The world exit is blocked; clear the doorway and retry.",
    create="Room creation could not be saved.",
    editor="Only the room owner or a room admin can change this room.",
    owner="Only the room owner can assign admins, transfer ownership or reset contents.",
    default="Default room could not be saved.",
    status="Status must be Open, Invite or Locked.",
    save="Room changes could not be saved.",
    online="Choose an online character.",
    switched="The selected player changed character; refresh the player list.",
    reconnected="The selected player reconnected; refresh the player list.",
    locked="Unlock the room before inviting guests.",
    invites="The invitation limit was reached.",
    revokearg="Select an invitation to revoke first.",
    adminarg="Choose a character and add or remove.",
    adminsave="Room admin change could not be saved.",
    xferarg="Choose another online character and keep or remove outgoing admin access.",
    xferchanged="The selected player changed; refresh the player list.",
    expired="This transfer proposal has expired or changed.",
    xfersave="Room transfer could not be saved.",
    occupied="Everyone must leave the room before resetting its contents.",
    recover="This room is recovering its saved contents; try again after recovery.",
    recovering="Room contents are recovering; retry the reset after recovery.",
    reset="Room reset could not be saved.",
    unknown="Unknown room operation. /room lists the commands.",
    empty="No matching rooms are available. Open rooms appear while their owners are online.",
    later="The server is busy; try again in a moment.",
    loading="Still loading rooms; try again in a moment.",
    prompt="Close the open prompt first.",
    noask="Type /room create for your room, or /room list shared or /room list visit.",
}

-- ---------------------------------------------------------------- per-event budgets
local used,reads,writes,tells,notes=0,0,0,0,0
local T=0                   -- sf.now() at the start of this event
local function can(c,r,w) return used+(c or 0)<=CALLS and reads+(r or 0)<=READS and writes+(w or 0)<=WRITES end
local function hc(f,...) if used>=CALLS then return nil,"budget" end used=used+1 return f(...) end
local function rd(f,...) if reads>=READS or used>=CALLS then return nil,"budget" end reads=reads+1 used=used+1 return f(...) end
local function wr(f,...) if writes>=WRITES or used>=CALLS then return nil,"budget" end writes=writes+1 used=used+1 return f(...) end
local function begin()
    used,reads,writes,tells,notes=0,0,0,0,0
    local t=hc(sf.now)
    if type(t)=="number" and t>T then T=t end
end

-- ---------------------------------------------------------------- text
local function uint(s,max)
    if type(s)~="string" or #s<1 or #s>10 or (#s>1 and string.byte(s,1)==48) then return nil end
    local n=0
    for i=1,#s do
        local b=string.byte(s,i)
        if b<48 or b>57 then return nil end
        n=n*10+b-48
    end
    if n>(max or IDMAX) then return nil end
    return n
end
local function trim(s)
    if type(s)~="string" then return "" end
    local a,b=1,#s
    while a<=b and string.byte(s,a)==32 do a=a+1 end
    while b>=a and string.byte(s,b)==32 do b=b-1 end
    return string.sub(s,a,b)
end
-- DIRECTOR TEXT (the strictest rule a name meets: an ask row, an announcement, a scene, a tell
-- and a record payload all take it): no ^ " \ ; % |, no control byte, no space at either end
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
local function istr(n) return ""..math.floor(n) end
local function pad(s,n) if #s>=n then return string.sub(s,1,n-1).." " end return s..string.rep(" ",n-#s) end
local function rtrim(s) local b=#s while b>0 and string.byte(s,b)==32 do b=b-1 end return string.sub(s,1,b) end
local function lastword(s)
    s=trim(s)
    for i=#s,1,-1 do if string.byte(s,i)==32 then return trim(string.sub(s,1,i-1)),string.sub(s,i+1) end end
    return "",s
end
local function contains(hay,needle)
    for i=1,#hay-#needle+1 do if string.sub(hay,i,i+#needle-1)==needle then return true end end
    return false
end
local function has(t,v) for _,x in ipairs(t) do if x==v then return true end end return false end
-- insertion sort (the sandbox has no table.sort); the lists here are short and mostly sorted
local function isort(t,lt)
    for i=2,#t do
        local v,j=t[i],i-1
        while j>=1 and (lt and lt(v,t[j]) or (not lt and v<t[j])) do t[j+1]=t[j] j=j-1 end
        t[j+1]=v
    end
    return t
end
local function keys(t) local l={} for k in pairs(t) do l[#l+1]=k end return l end
-- the shape of an actor handle (SFP_ValidActor), checked before a received one is used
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

-- ---------------------------------------------------------------- who is who
local K={}                  -- actor -> {acct=, char=, epoch=, name=, ep=}: logged-in players this VM knows
local ON={}                 -- character -> actor
local NAMES={}              -- character -> name
local EP=0
local HOLDQ,HELD={},{}      -- character -> "check" (hold it if it owns a room) | "lift" (hold or lift)
local function valid_key(x)
    return type(x)=="table" and type(x.account)=="number" and type(x.character)=="number" and x.account>=1 and x.character>=1
end
local function forget(a)
    local k=K[a]
    if k then
        if ON[k.char]==a then ON[k.char]=nil end
        K[a]=nil
    end
end
local function learn(a,key)
    forget(a)
    EP=EP+1
    local k={acct=key.account,char=key.character,epoch=key.epoch,name=dtext(key.name,60) or "Someone",ep=EP}
    K[a]=k ON[k.char]=a NAMES[k.char]=k.name
    if not HELD[k.char] then HOLDQ[k.char]=HOLDQ[k.char] or "check" end
    return k
end
-- is actor a still the very identity (epoch) a binding was made with
local function same(a,ep) local k=a and K[a] return k~=nil and k.ep==ep end

-- ---------------------------------------------------------------- the records, on sf.data
-- 0.1.0's record calls on top of sf.data, each charging the budgets it spends. A new row (no id)
-- takes sf.data.next_id(kind) first, one more write, which goes on from every 0.1.0 id.
local DS=sf.data
local function rkey(kind,id) local s=istr(id) return kind.."."..string.rep("0",10-#s)..s end
local function rtags(row) return {a=row.a or "",b=row.b or "",n=row.n or 0,m=row.m or 0} end
local function rrow(id,v,ver,t) return {id=id,a=t.a,b=t.b,n=t.n,m=t.m,data=type(v)=="string" and v or nil,version=ver} end
-- a find entry as a row; nil for a key that is not "<kind>.<ten digits>"
local function erow(kind,e)
    local s,id=string.sub(e.key,#kind+2),0
    if #s~=10 then return nil end
    for i=1,10 do
        local b=string.byte(s,i)
        if b<48 or b>57 then return nil end
        id=id*10+b-48
    end
    if id<1 or id>IDMAX then return nil end
    return rrow(id,e.value,e.version,e.tags)
end
-- row | nil, reason ("none", "corrupt", "unavailable", "budget")
local function rec_get(kind,id)
    local v,ver,t=rd(DS.get,"server",rkey(kind,id))
    if v==nil then return nil,ver end
    return rrow(id,v,ver,t)
end
local function rec_find(kind,where,opts)
    local w={prefix=kind.."."}
    for k,x in pairs(where) do w[k]=x end
    local list,total=rd(DS.find,"server",w,opts)
    if type(list)~="table" then return nil,total end
    local rows={}
    for _,e in ipairs(list) do rows[#rows+1]=erow(kind,e) end
    return rows,total
end
-- id, version | nil, reason
local function rec_put(kind,row,version)
    local v,why=wr(DS.put,"server",rkey(kind,row.id),row.data or "",{version=version,tags=rtags(row)})
    if not v then return nil,why end
    return row.id,v
end
-- ops {"put", kind, row [, version]} | {"del", kind, id [, version]}, all or none:
-- {{id=, version=}, ...} | nil, reason
local function rec_batch(ops)
    local d,ids={}, {}
    for i,o in ipairs(ops) do
        local put,id=o[1]=="put",o[3]
        if put then id=o[3].id end
        if put and not id then
            local why
            id,why=wr(DS.next_id,o[2])
            if not id then return nil,why end
        end
        ids[i]=id
        if put then d[i]={"put","server",rkey(o[2],id),o[3].data or "",{version=o[4],tags=rtags(o[3])}}
        else d[i]={"del","server",rkey(o[2],id),{version=o[4]}} end
    end
    local res,why=wr(DS.batch,d)
    if type(res)~="table" then return nil,why end
    for i=1,#d do res[i]={id=ids[i],version=res[i]} end
    return res
end

-- ---------------------------------------------------------------- the records, cached
local AREA,AREA_READY,AREA_NAME=nil,false,"Room"
local ROOM,NROOM={},0       -- id -> room | false (no such row)
local BAD={}                -- id -> true: its room row is there but no longer decodes
local OWNED,ADMOF,DEF={}, {}, {}   -- char -> {ids}; char -> {room=admin row id}; char -> default | false
local function row_of(r) return {id=r.id,a=istr(r.owner),n=r.status,m=r.area,data="R1\n"..istr(r.ov).."\n"..r.name} end
local function parse_room(w)
    if type(w)~="table" or type(w.id)~="number" or type(w.n)~="number" or type(w.m)~="number" then return nil end
    local f=sf.split(w.data or "","\n",3)
    local owner,ov=uint(w.a),uint(f[2] or "")
    if not owner or owner<1 or f[1]~="R1" or not ov or w.n<0 or w.n>2 then return nil end
    return {id=w.id,owner=owner,status=w.n,area=w.m,ov=ov,name=dtext(f[3] or "",NAME_MAX) or "Room",ver=w.version}
end
local function cache(id,r) if ROOM[id]==nil then NROOM=NROOM+1 end ROOM[id]=r end
local function uncache(id) if ROOM[id]~=nil then NROOM=NROOM-1 end ROOM[id]=nil end
local function get_room(id)
    local r=ROOM[id]
    if r~=nil then return r end
    local w,why=rec_get("room",id)
    if not w then
        -- a row whose text no longer decodes is no room, as an unreadable one was
        if why=="corrupt" then BAD[id]=true end
        if why=="none" or why=="corrupt" then cache(id,false) return false end
        return nil
    end
    r=parse_room(w) or false
    cache(id,r)
    return r
end
-- every row of a query (at most 8 pages of 32), nil when the reads ran out
local function find_all(kind,where)
    local out,page={},1
    while true do
        local rows,total=rec_find(kind,where,{page=page,per=32})
        if type(rows)~="table" then return nil end
        for _,w in ipairs(rows) do out[#out+1]=w end
        if #rows<32 or #out>=total or page>=8 then return out end
        page=page+1
    end
end
-- the rooms a character owns in this map's area (ascending), nil when not readable now
local function owned(char)
    local o=OWNED[char]
    if o or not AREA then return o or {} end
    local rows=find_all("room",{a=istr(char),m=AREA})
    if not rows then return nil end
    o={}
    for _,w in ipairs(rows) do
        local r=parse_room(w)
        if r and r.owner==char then
            o[#o+1]=r.id
            if ROOM[r.id]==nil then cache(r.id,r) end
        end
    end
    OWNED[char]=o
    return o
end
-- the rooms of this area a character is a room admin of: {room=admin row id}
local function adminof(char)
    local a=ADMOF[char]
    if a or not AREA then return a or {} end
    local rows=find_all("admin",{a=istr(char),m=AREA})
    if not rows then return nil end
    a={}
    for _,w in ipairs(rows) do a[w.n]=w.id end
    ADMOF[char]=a
    return a
end
-- 2 owner, 1 room admin, 0 neither; nil when it cannot be read now
local function role(char,r)
    if r.owner==char then return 2 end
    if r.area==AREA then
        local a=adminof(char)
        if not a then return nil end
        return a[r.id] and 1 or 0
    end
    local rows=rec_find("admin",{n=r.id,a=istr(char)},{per=1})
    if type(rows)~="table" then return nil end
    return #rows>0 and 1 or 0
end
local function default_of(char)
    local d=DEF[char]
    if d~=nil then return d end
    if char>IDMAX then DEF[char]=false return false end
    local w,why=rec_get("default",char)
    if not w then
        if why=="none" then DEF[char]=false return false end
        -- unreadable: a default that names no room (/room default writes over it)
        if why=="corrupt" then DEF[char]={room=0,area=0} return DEF[char] end
        return nil
    end
    d={room=w.n,area=w.m}
    DEF[char]=d
    return d
end
local function name_of(char)
    local n=NAMES[char]
    if n then return n end
    if not can(1) then return "Someone" end
    local s,why=hc(sf.character_name,char)
    if type(s)=="string" then
        n=dtext(s,60) or "Someone"
        NAMES[char]=n
        return n
    end
    return why and "Someone" or "Deleted character"
end

-- ---------------------------------------------------------------- session state (VM only)
local INV={}                -- {room=, g=guest actor, gep=, gchar=, h=host actor, hep=}
local OFFER={}              -- target actor -> {room=, ver=, keep=, exp=, token=, from=, fep=, fchar=, facct=, tep=}
local OCC={}                -- actor -> {room=, owner=, ov=, ep=, h=, hep=, build=}: admissions
local LEAVE={}              -- actor -> true: to be put out, the exit was blocked
local ASK={}                -- actor -> the open choice
local VIEW,PEER={}, {}      -- peer -> window state; actor -> peer
local TOUCH={}              -- actor -> true: their window needs the new state
local OFF={}                -- character -> T when last found offline
local DIRTY=false           -- an admission may have ended: sweep before the event returns
local TOKEN=0

-- ---------------------------------------------------------------- output
local function send(p,s) if p and can(1) then return hc(sf.send_to,p,s) end end
local function tell(a,text) if tells<TELLS and can(1) then tells=tells+1 return hc(sf.tell,a,string.sub(text,1,200)) end end
local function tell_lines(a,L) if tells<TELLS and can(1) then tells=tells+1 return hc(sf.tell_lines,a,L) end end
local function note(a,text,tone)
    local p=sf.split(text,";")
    local t=dtext(table.concat(p,","),80)   -- DIRECTOR TEXT has no ';'
    if t and notes<NOTES and can(1) then notes=notes+1 hc(sf.announce,a,t,"tone="..(tone or "accent").." secs=4") end
end
local function touch(a) if a then TOUCH[a]=true end end
-- c = {a=actor, k=identity, peer=<window peer>, door=<chooser at a doorway>}
local function say(c,text,bad)
    if c.peer then send(c.peer,MAGIC.."\nsay\n"..(bad and "bad" or "muted").."\n"..text) return end
    if c.door and bad then note(c.a,text,"bad") end
    tell(c.a,text)
end
-- a success the console has nowhere else to show (the window repaints instead). win: what the
-- window says when its repaint shows nothing new either (an offer sent, a reset room the owner
-- stands outside of), as its status line
local function done(c,text,win)
    if c.peer then if win then send(c.peer,MAGIC.."\nsay\nmuted\n"..win) end
    elseif not c.door then tell(c.a,text) end
end

-- ---------------------------------------------------------------- admissions
local function put_out(a)
    local ok,why=hc(sf.instance_leave,a)
    if ok then OCC[a]=nil LEAVE[a]=nil touch(a) return true end
    if why~="none" then LEAVE[a]=true else OCC[a]=nil LEAVE[a]=nil end
    return false,why
end
local function build(a,o,on)
    if o.build~=on and can(1) then
        local ok,why=hc(sf.instance_build,a,on)
        if ok or why=="none" then o.build=on end
    end
end
-- RoomRetireIdentity: invitations and offers bound to this actor's identity end
local function retire(a)
    for i=#INV,1,-1 do local v=INV[i] if v.g==a or v.h==a then table.remove(INV,i) end end
    OFFER[a]=nil
    for t,o in pairs(OFFER) do if o.from==a then OFFER[t]=nil end end
    ASK[a]=nil
end
-- an identity change (login, logout, character switch, bad standing): every session grant of the
-- old identity ends and a player inside leaves first, as the native rooms did on such a change
local function changed(a)
    retire(a)
    forget(a)
    local o=OCC[a]
    if o or hc(sf.instance_of,a) then
        if not put_out(a) and o then build(a,o,false) end
    end
    DIRTY=true
    touch(a)
end
-- who this actor is right now, asked of the host (an identity event, the acting player, every
-- target). The same account, character and login epoch is the same session: a new name is a
-- rename and changes nothing else. Anything else is a new identity.
local function fresh(a)
    local key,why=hc(sf.actor_key,a)
    local k=K[a]
    if not valid_key(key) then
        -- only "none" (logged out, not their own character, bad standing) ends what they hold;
        -- a host that cannot answer now ends nothing
        if why~="none" then return nil,why or "refused" end
        if k then changed(a) end
        return nil
    end
    if k and k.acct==key.account and k.char==key.character and k.epoch==key.epoch then
        local n=dtext(key.name,60)
        if n then k.name=n NAMES[k.char]=n end
        return k
    end
    if k then changed(a) end
    return learn(a,key)
end
-- the player's own list page size (sf_resultsperpage), at most cap
local function psize(a,cap)
    local n=hc(sf.page_size,a)
    if type(n)~="number" or n<1 then n=10 end
    return math.min(math.floor(n),cap)
end
local function owner_online(char,ttl)
    local a=ON[char]
    if a then return a end
    if OFF[char] and T-OFF[char]<(ttl or 10) then return nil end
    if not can(2) then return nil end
    local x=hc(sf.actor_by_character,char)
    if type(x)=="string" and actor_shape(x) then
        local k=fresh(x)
        if k and k.char==char then return x end
    end
    OFF[char]=T
    return nil
end
-- RoomInvitationHost: the actor whose live invitation admits identity k into room id
local function inv_host(a,k,id)
    local r=ROOM[id]
    if not r then return nil end
    for _,v in ipairs(INV) do
        if v.room==id and v.g==a and v.gep==k.ep and same(v.h,v.hep) then
            local ro=role(K[v.h].char,r)
            if ro and ro>0 then return v.h end
        end
    end
    return nil
end
-- SF_Room_Frame for one occupant: true = no longer admitted, nil = cannot tell now
local function revoked(a,o)
    local k=K[a]
    if not k or k.ep~=o.ep then return true end
    local r=ROOM[o.room]
    if r==nil then r=get_room(o.room) if r==nil then return nil end end
    if r==false then return true end
    local ro=role(k.char,r)
    if ro==nil then return nil end
    if ro>0 then return false end
    return r.owner~=o.owner or r.ov~=o.ov or not same(o.h,o.hep)
end
local function sweep()
    DIRTY=false
    for _,a in ipairs(keys(OCC)) do
        local o=OCC[a]
        if not can(3,2) then DIRTY=true return end
        if o and revoked(a,o)==true and not put_out(a) then build(a,o,false) end
    end
end
-- the build grant follows the role of everyone inside room id
local function regrant(id)
    local r=ROOM[id]
    if r then
        for a,o in pairs(OCC) do
            if o.room==id then
                local k=K[a]
                local ro=k and role(k.char,r)
                if ro then build(a,o,ro>0) end
            end
        end
    end
    DIRTY=true
end
local function admit(a,k,r,h,ro)
    local prev=OCC[a]
    local o={room=r.id,owner=r.owner,ov=r.ov,ep=k.ep,h=h,hep=h and K[h] and K[h].ep,build=prev and prev.room==r.id and prev.build or false}
    OCC[a]=o LEAVE[a]=nil
    build(a,o,ro>0)
end
local ENTER_WHY={blocked=M.arrival,old=M.old,unavailable=M.load,recovering=M.recover,denied=M.noarea,budget=M.later,none=M.template}
-- RoomEnter: the admission rule, then the host's travel
local function go(c,r)
    local a,k=c.a,c.k
    if r.area~=AREA then return say(c,M.template,true) end
    local ro=role(k.char,r)
    if ro==nil then return say(c,M.later,true) end
    local h=inv_host(a,k,r.id)
    if ro==0 and (r.status==LOCKED or (not h and (r.status~=OPEN or not owner_online(r.owner)))) then return say(c,M.access,true) end
    h=h or owner_online(r.owner)
    local o=OCC[a]
    if not (o and o.room==r.id and hc(sf.instance_of,a)==r.id) then
        local ok,why=hc(sf.instance_enter,a,r.id)
        if not ok then
            if why=="busy" then
                local info=hc(sf.actor_info,a)
                return say(c,(type(info)=="table" and info.alive==false) and M.dead or M.busy,true)
            end
            return say(c,ENTER_WHY[why] or M.template,true)
        end
    end
    admit(a,k,r,h,ro)
    touch(a)
    return true
end

-- ---------------------------------------------------------------- lists
-- RoomListMatch: the ids a list shows (ascending), nil when not everything can be read now
local function list_ids(a,k,filter)
    local ids,seen={}, {}
    local function add(id) if not seen[id] then seen[id]=true ids[#ids+1]=id end end
    if filter~="visit" then
        local ad=adminof(k.char)
        if not ad then return nil end
        for id in pairs(ad) do add(id) end
    end
    if filter=="mine" then
        local o=owned(k.char)
        if not o then return nil end
        for _,id in ipairs(o) do add(id) end
    elseif filter=="shared" then
        for _,v in ipairs(INV) do
            if v.g==a and v.gep==k.ep and not seen[v.room] then
                local r=get_room(v.room)
                if r==nil then return nil end
                if r and r.area==AREA and inv_host(a,k,v.room) then add(v.room) end
            end
        end
    else
        -- best effort, as "online" is: an owner whose rooms cannot be read in this event is
        -- left out until the tick has read them
        for ch in pairs(ON) do
            for _,id in ipairs(owned(ch) or {}) do
                local r=get_room(id)
                if r and r.status==OPEN then add(id) end
            end
        end
    end
    return isort(ids)
end
local function page_rows(a,k,ids,page,per)
    if not ids then return nil end
    local total=#ids
    local pages=math.max(1,(total+per-1)//per)
    page=math.min(math.max(page or 1,1),pages)
    local rows={}
    for i=(page-1)*per+1,math.min(total,page*per) do
        local r=get_room(ids[i])
        if r==nil then return nil end
        if r then
            local ro=role(k.char,r)
            if ro==nil then return nil end
            rows[#rows+1]={r=r,ro=ro,inv=inv_host(a,k,r.id)~=nil}
        end
    end
    return rows,page,pages,total
end
-- SF_RoomDB_GetDefault: the default room if still accessible here, else the lowest one
local function def_room(k)
    local d,o,ad=default_of(k.char),owned(k.char),adminof(k.char)
    if d==nil or not o or not ad then return 0 end
    if d and d.area==AREA and (has(o,d.room) or ad[d.room]) then return d.room end
    local best=o[1]
    for id in pairs(ad) do if not best or id<best then best=id end end
    return best or 0
end
local function admins_page(r,page,per)
    page=math.max(page or 1,1)
    local rows,total=rec_find("admin",{n=r.id},{page=page,per=per})
    if type(rows)~="table" then return nil end
    local pages=math.max(1,(total+per-1)//per)
    if page>pages then
        page=pages
        rows,total=rec_find("admin",{n=r.id},{page=page,per=per})
        if type(rows)~="table" then return nil end
    end
    local out={}
    for _,w in ipairs(rows) do local ch=uint(w.a) if ch then out[#out+1]={char=ch,name=name_of(ch)} end end
    return out,page,pages,total
end
local function invitees(id)
    local out,seen={}, {}
    for _,x in ipairs(INV) do
        if x.room==id and same(x.g,x.gep) and not seen[x.gchar] then seen[x.gchar]=true out[#out+1]={char=x.gchar,name=K[x.g].name} end
    end
    return out
end
-- the online characters, but a (the host replays every login to a VM that starts mid-map)
local function people(a)
    local t={}
    for x,k in pairs(K) do if x~=a then t[#t+1]={a=x,k=k} end end
    return isort(t,function(p,q) return string.lower(p.k.name)<string.lower(q.k.name) end)
end

-- ---------------------------------------------------------------- holds and asks
local function hold(char)
    HOLDQ[char]=nil HELD[char]=true
    local ok,why=hc(sf.character_hold,char,HOLD)
    if not ok and why~="none" then HOLDQ[char]="check" end
end
-- a character is held while it owns a room anywhere. "check" (first sight: a hold lost when a
-- VM failed between a creation and its hold) only holds; "lift" (the outgoing owner of a
-- transfer) holds or lifts. Queued for the tick when this event cannot ask.
local function rehold(char,lift)
    if lift or not HOLDQ[char] then HOLDQ[char]=lift and "lift" or "check" end
    if not can(2,1) then return end
    local rows,total=rec_find("room",{a=istr(char)},{per=1})
    if type(rows)~="table" then return end
    if total>0 or HOLDQ[char]=="lift" then
        local ok,why=hc(sf.character_hold,char,total>0 and HOLD or nil)
        if not ok and why~="none" then return end
    end
    HOLDQ[char]=nil HELD[char]=true
end
-- a follow-up ask in a player's own answer is never rated; a refused one is dropped (the player
-- presses Use again, and an offer was also told in the console)
local function ask(a,id,title,rows,state)
    local ok,why=hc(sf.ask,a,id,title,rows)
    if ok then ASK[a]=state return true end
    return false,why
end

-- ---------------------------------------------------------------- the verbs
local H={}
local function room_arg(c,s)
    local id=uint(trim(s or ""))
    if not id or id<1 then say(c,M.badid,true) return nil end
    local r=get_room(id)
    if r==nil then say(c,M.later,true) return nil end
    if r==false then say(c,M.gone,true) return nil end
    return r
end
-- RoomToken: the window passes the version it showed; the typed forms pass none
local function token(c,r,ver)
    if ver==nil or ver==r.ver then return true end
    say(c,M.stale,true)
    touch(c.a)
    return false
end
local function gate(c,r,need)
    local ro=role(c.k.char,r)
    if ro==nil then say(c,M.later,true) return nil end
    if ro<1 then say(c,M.editor,true) return nil end
    if ro<need then say(c,M.owner,true) return nil end
    return ro
end
local function editable(c,s,ver,need)
    local r=room_arg(c,s)
    if r and gate(c,r,need) and token(c,r,ver) then return r end
    return nil
end

-- create: enter the room you own here (your default first), or make it
function H.create(c)
    if not AREA_READY then return say(c,M.notready,true) end
    local k=c.k
    local o,d=owned(k.char),default_of(k.char)
    if not o or d==nil then return say(c,M.loading,true) end
    if #o>0 then
        local r=get_room((d and d.area==AREA and has(o,d.room)) and d.room or o[1])
        if not r then return say(c,M.later,true) end
        return go(c,r)
    end
    if not can(9,2,1) then return say(c,M.later,true) end
    local id,why=hc(sf.instance_create,AREA)
    if not id then return say(c,why=="rate" and M.later or M.create,true) end
    local r={id=id,owner=k.char,status=INVITE,area=AREA,ov=1,name=AREA_NAME,ver=1}
    -- the room and the first default in one transaction, as SF_RoomDB_CreateLayout
    local ops={{"put","room",row_of(r),0}}
    if not d and k.char<=IDMAX then ops[2]={"put","default",{id=k.char,a=istr(k.char),n=id,m=AREA},0} end
    local res,bwhy=rec_batch(ops)
    if type(res)~="table" then
        hc(sf.instance_delete,id)
        return say(c,(bwhy=="rate" or bwhy=="budget") and M.later or M.create,true)
    end
    r.ver=res[1] and res[1].version or 1
    cache(id,r)
    o[#o+1]=id
    if ops[2] then DEF[k.char]={room=id,area=AREA} end
    hold(k.char)
    return go(c,r)
end
function H.enter(c,s,ver)
    local r=room_arg(c,s)
    if r and token(c,r,ver) then go(c,r) end
end
function H.leave(c)
    local ok,why=hc(sf.instance_leave,c.a)
    if ok then OCC[c.a]=nil LEAVE[c.a]=nil touch(c.a) return end
    say(c,why=="budget" and M.later or M.exit,true)
end
local function update(c,r,name,status)
    local n={id=r.id,owner=r.owner,status=status,area=r.area,ov=r.ov,name=name}
    local id,v=rec_put("room",row_of(n),r.ver)
    if not id then
        if v=="stale" then uncache(r.id) say(c,M.stale,true) touch(c.a)
        else say(c,(v=="budget" or v=="rate") and M.later or M.save,true) end
        return false
    end
    r.name,r.status,r.ver=name,status,v
    touch(c.a)
    return true
end
function H.name(c,s,ver,text)
    local r=editable(c,s,ver,1)
    if not r then return end
    local name=dtext(text or "",NAME_MAX)
    if not name then return say(c,M.save,true) end
    if update(c,r,name,r.status) then done(c,"Room "..r.id.." is now called '"..name.."'.") end
end
function H.status(c,s,ver,word)
    local r=editable(c,s,ver,1)
    if not r then return end
    local st=WORD[string.lower(trim(word or ""))]
    if not st then return say(c,M.status,true) end
    if update(c,r,r.name,st) then done(c,"'"..r.name.."' is now "..STATUS[st]..".") end
end
function H.default(c,s,ver)
    local r=editable(c,s,ver,1)
    if not r then return end
    local ch=c.k.char
    local id,why=nil,"none"
    if ch<=IDMAX then id,why=rec_put("default",{id=ch,a=istr(ch),n=r.id,m=r.area}) end
    if not id then return say(c,(why=="budget" or why=="rate") and M.later or M.default,true) end
    DEF[ch]={room=r.id,area=r.area}
    touch(c.a)
    done(c,"'"..r.name.."' is your default room.")
end
function H.reset(c,s,ver)
    local r=editable(c,s,ver,2)
    if not r then return end
    local ok,why=hc(sf.instance_reset,r.id)
    if not ok then return say(c,why=="busy" and M.occupied or why=="recovering" and M.recovering or M.reset,true) end
    touch(c.a)
    done(c,"'"..r.name.."' has its starting furnishings again.","The starting furnishings are back.")
end
-- a name among the online characters this VM knows: exact, then a unique start, then a unique part
local function by_name(s)
    local want=string.lower(s)
    local exact,starts,parts={}, {}, {}
    for a,k in pairs(K) do
        local n=string.lower(k.name)
        if n==want then exact[#exact+1]=a
        elseif string.sub(n,1,#want)==want then starts[#starts+1]=a
        elseif contains(n,want) then parts[#parts+1]=a end
    end
    for _,set in ipairs({exact,starts,parts}) do
        if #set==1 then return set[1] end
        if #set>1 then return nil,#set.." characters match that name; use the character number from /room people." end
    end
    return nil
end
-- an online character: "@<actor>:<character>" from the window (the identity it showed), a
-- character number, a name, or nothing = the one the player aims at
local function target(c,s,changedmsg,missing)
    s=trim(s or "")
    if string.byte(s,1)==64 then
        local f=sf.split(string.sub(s,2),":",2)
        local x,ch=f[1],uint(f[2] or "")
        if not actor_shape(x) or not ch then say(c,missing or M.online,true) return nil end
        local k=K[x] and fresh(x)
        if not k then say(c,changedmsg or M.reconnected,true) return nil end
        if k.char~=ch then say(c,changedmsg or M.switched,true) return nil end
        return x,k
    end
    local x,err
    if s=="" then
        x=hc(sf.actor_aim,c.a,AIM)
        if type(x)~="string" then x=nil end
    elseif uint(s) then x=(uint(s)>=1) and owner_online(uint(s)) or nil
    else x,err=by_name(s) end
    local k=x and actor_shape(x) and fresh(x)
    if not k then say(c,err or missing or M.online,true) return nil end
    return x,k
end
function H.invite(c,s,ver,who)
    local r=editable(c,s,ver,1)
    if not r then return end
    local t,tk=target(c,who)
    if not t then return end
    if r.status==LOCKED then return say(c,M.locked,true) end
    local v
    for _,x in ipairs(INV) do if x.room==r.id and x.g==t and x.gep==tk.ep then v=x break end end
    if not v then
        if #INV>=INVITES then
            for i=#INV,1,-1 do local x=INV[i] if not same(x.g,x.gep) or not same(x.h,x.hep) then table.remove(INV,i) end end
        end
        if #INV>=INVITES then return say(c,M.invites,true) end
        v={room=r.id,g=t,gep=tk.ep,gchar=tk.char}
        INV[#INV+1]=v
    end
    v.h,v.hep=c.a,c.k.ep
    local msg="Invited to "..r.name..". Choose Shared / Invited rooms at its doorway."
    tell(t,msg)
    note(t,"Invited to "..r.name)
    local p=PEER[t]
    if p and VIEW[p] and VIEW[p].open then send(p,MAGIC.."\nsay\nmuted\n"..msg) end
    touch(t) touch(c.a)
    done(c,"Invited "..tk.name.." to '"..r.name.."'.")
end
function H.revoke(c,s,ver,who)
    local r=editable(c,s,ver,1)
    if not r then return end
    who=trim(who or "")
    local ch=uint(who)
    if not ch and who~="" then
        local want=string.lower(who)
        for _,x in ipairs(INV) do if x.room==r.id and K[x.g] and string.lower(K[x.g].name)==want then ch=x.gchar end end
    end
    if not ch then return say(c,M.revokearg,true) end
    local n=0
    for i=#INV,1,-1 do local x=INV[i] if x.room==r.id and x.gchar==ch then table.remove(INV,i) n=n+1 end end
    touch(c.a)
    done(c,n>0 and "Invitation withdrawn." or "That character has no invitation to this room.")
end
function H.members(c,s,page)
    local r=room_arg(c,s)
    if not r or not gate(c,r,1) then return end
    local per=psize(c.a,MCAP)
    local rows,pg,pages,total=admins_page(r,page,per)
    if not rows then return say(c,M.later,true) end
    local L={"Room admins of '"..r.name.."' (page "..pg.."/"..pages..")"}
    if total==0 then L[2]="This room has no permanent Room Admins."
    else
        L[2]="CHARACTER  NAME"
        for _,x in ipairs(rows) do L[#L+1]=pad(istr(x.char),11)..x.name end
        L[#L+1]="Showing "..((pg-1)*per+1).."-"..((pg-1)*per+#rows).." of "..total.."."
    end
    local names={}
    for _,x in ipairs(invitees(r.id)) do names[#names+1]=x.name.." ("..x.char..")" end
    if #names>0 then L[#L+1]=string.sub("Invited: "..table.concat(names,", "),1,200) end
    tell_lines(c.a,L)
end
function H.admin(c,s,ver,who,op)
    local r=editable(c,s,ver,2)
    if not r then return end
    op=string.lower(trim(op or ""))
    who=trim(who or "")
    local ch
    if string.byte(who,1)==64 then ch=uint(sf.split(string.sub(who,2),":",2)[2] or "")
    elseif uint(who) then ch=uint(who)
    elseif who~="" then local x=by_name(who) ch=x and K[x] and K[x].char end
    if not ch or ch<1 or (op~="add" and op~="remove") then return say(c,M.adminarg,true) end
    if not can(15,5,2) then return say(c,M.later,true) end
    -- a character must exist to be added; one deleted since can still be removed (the native
    -- tables dropped those rows by trigger, which no plugin can do)
    local nm,why=hc(sf.character_name,ch)
    if type(nm)~="string" and (why or op=="add") then return say(c,why and M.later or M.adminarg,true) end
    if ch==r.owner then return say(c,M.adminsave,true) end
    -- one row per (room, character): looked up, then written in the same event (one VM, one
    -- writer: nothing can come between)
    local rows=rec_find("admin",{n=r.id,a=istr(ch)},{per=1})
    if type(rows)~="table" then return say(c,M.later,true) end
    local row,ops=rows[1],{}
    if op=="add" then
        if not row then ops[1]={"put","admin",{a=istr(ch),n=r.id,m=r.area}} end
    else
        local d=default_of(ch)
        if d==nil then return say(c,M.later,true) end
        if row then ops[1]={"del","admin",row.id} end
        if d and d.room==r.id then ops[#ops+1]={"del","default",ch} end
    end
    -- SF_RoomDB_Admin raises the room's metadata version with the membership
    ops[#ops+1]={"put","room",row_of(r),r.ver}
    local res,why2=rec_batch(ops)
    if type(res)~="table" then
        if why2=="stale" then uncache(r.id) DEF[ch]=nil ADMOF[ch]=nil say(c,M.stale,true) touch(c.a) return end
        return say(c,(why2=="rate" or why2=="budget") and M.later or M.adminsave,true)
    end
    r.ver=res[#ops] and res[#ops].version or r.ver+1
    if op=="add" then
        if not row and ADMOF[ch] and r.area==AREA and res[1] then ADMOF[ch][r.id]=res[1].id end
    else
        if ADMOF[ch] then ADMOF[ch][r.id]=nil end
        if DEF[ch] and DEF[ch].room==r.id then DEF[ch]=false end
    end
    regrant(r.id)
    local p=PEER[c.a]
    if p and VIEW[p] then VIEW[p].mroom=r.id VIEW[p].mpage=1 end
    touch(c.a)
    touch(ON[ch])
    local name=dtext(nm or "",60) or "A deleted character"
    done(c,op=="add" and (name.." is now a room admin of '"..r.name.."'.") or (name.." is no longer a room admin of '"..r.name.."'."))
end
local function offer_notify(t,o,r,from)
    tell_lines(t,{from.." offers you the room '"..r.name.."'.",
        "Accepting transfers ownership to this character and preserves your existing personal room: /room accept "..r.id.." "..o.token.." within "..OFFER_SECS.." seconds."})
    local p=PEER[t]
    local v=p and VIEW[p]
    if v and v.open then send(p,MAGIC.."\nof\n"..r.id.."\n"..o.token.."\n"..r.name.."\n"..from)
    else ask(t,"xfer","Accept this room?",{dtext("Accept "..r.name,40) or "Accept","Decline"},{id="xfer",room=r.id,token=o.token,ep=o.tep}) end
end
function H.transfer(c,s,ver,who,op)
    local r=editable(c,s,ver,2)
    if not r then return end
    op=string.lower(trim(op or ""))
    if op~="keep" and op~="remove" then return say(c,M.xferarg,true) end
    local t,tk=target(c,who,M.xferchanged,M.xferarg)
    if not t then return end
    if tk.char==c.k.char then return say(c,M.xferarg,true) end
    TOKEN=TOKEN%IDMAX+1
    local o={room=r.id,ver=r.ver,keep=op=="keep",exp=T+OFFER_SECS,token=TOKEN,from=c.a,fep=c.k.ep,fchar=c.k.char,facct=c.k.acct,tep=tk.ep}
    OFFER[t]=o
    offer_notify(t,o,r,c.k.name)
    done(c,"Offered '"..r.name.."' to "..tk.name..". They have "..OFFER_SECS.." seconds to accept.",
        "Offered to "..tk.name..". They have "..OFFER_SECS.." seconds to accept.")
end
function H.accept(c,s,tok)
    local r=room_arg(c,s)
    if not r then return end
    local o,t=OFFER[c.a],uint(trim(tok or ""))
    if not o or o.room~=r.id or o.token~=t or T>=o.exp or o.tep~=c.k.ep or not same(o.from,o.fep) or r.owner~=o.fchar or r.ver~=o.ver then
        return say(c,M.expired,true)
    end
    if not can(20,6,3) then return say(c,M.later,true) end
    local into,out=c.k.char,o.fchar
    local rows=rec_find("admin",{n=r.id,a=istr(into)},{per=1})
    local din=default_of(into)
    local dout=false
    if not o.keep then dout=default_of(out) end
    if type(rows)~="table" or din==nil or dout==nil then return say(c,M.later,true) end
    local w=hc(sf.wall)
    local epoch=(type(w)=="table" and type(w.epoch)=="number") and w.epoch or 0
    -- SF_RoomDB_Transfer, one transaction: the incoming owner's admin row goes, the owner and the
    -- owner version change, the outgoing owner stays as admin or loses this default, the
    -- incoming one gets a default only if they have none, and the audit row
    local ops={}
    if rows[1] then ops[1]={"del","admin",rows[1].id} end
    local n={id=r.id,owner=into,status=r.status,area=r.area,ov=r.ov+1,name=r.name}
    ops[#ops+1]={"put","room",row_of(n),r.ver}
    local roomop,adminop=#ops,nil
    if o.keep then ops[#ops+1]={"put","admin",{a=istr(out),n=r.id,m=r.area}} adminop=#ops
    elseif dout and dout.room==r.id then ops[#ops+1]={"del","default",out} end
    if din==false and into<=IDMAX then ops[#ops+1]={"put","default",{id=into,a=istr(into),n=r.id,m=r.area},0} end
    ops[#ops+1]={"put","audit",{n=r.id,a=istr(out),b=istr(into),data=(o.keep and "1" or "0").." "..istr(o.facct).." "..istr(epoch)}}
    local res,why=rec_batch(ops)
    if type(res)~="table" then
        if why=="stale" then uncache(r.id) DEF[into]=nil DEF[out]=nil ADMOF[into]=nil end
        return say(c,(why=="rate" or why=="budget") and M.later or M.xfersave,true)
    end
    r.owner,r.ov,r.ver=into,r.ov+1,res[roomop] and res[roomop].version or r.ver+1
    local aid=adminop and res[adminop] and res[adminop].id
    local ol=OWNED[out]
    if ol then for i=#ol,1,-1 do if ol[i]==r.id then table.remove(ol,i) end end end
    if OWNED[into] and r.area==AREA then OWNED[into][#OWNED[into]+1]=r.id isort(OWNED[into]) end
    if ADMOF[into] then ADMOF[into][r.id]=nil end
    if aid and ADMOF[out] and r.area==AREA then ADMOF[out][r.id]=aid end
    if dout and dout.room==r.id then DEF[out]=false end
    if din==false then DEF[into]={room=r.id,area=r.area} end
    OFFER[c.a]=nil
    for i=#INV,1,-1 do if INV[i].room==r.id then table.remove(INV,i) end end
    hold(into)
    rehold(out,true)
    regrant(r.id)           -- and DIRTY: every guest admission ends with the owner version
    touch(c.a) touch(o.from)
    done(c,"You now own '"..r.name.."'.")
    tell(o.from,c.k.name.." accepted the room '"..r.name.."'.")
end
local TITLE={mine="Your rooms",shared="Shared / Invited rooms",visit="Open rooms"}
function H.list(c,filter,page)
    local per=psize(c.a,TCAP)
    local rows,pg,pages,total=page_rows(c.a,c.k,list_ids(c.a,c.k,filter),page,per)
    if not rows then return say(c,M.loading,true) end
    local def=def_room(c.k)
    local here=OCC[c.a] and OCC[c.a].room
    local L={TITLE[filter].." (page "..pg.."/"..pages..")"}
    if total==0 then
        L[2]=filter=="mine" and "Create your personal room in the Home Map room area: /room create." or M.empty
    else
        L[2]="ID         NAME                          ROLE   STATUS  OWNER"
        for _,x in ipairs(rows) do
            local r=x.r
            L[#L+1]=rtrim(pad(istr(r.id),11)..pad(r.name,30)..pad(ROLE[x.ro],7)..pad(STATUS[r.status],8)..name_of(r.owner)..
                (r.id==def and " *" or "")..(x.inv and " (invited)" or "")..(r.id==here and " (you are here)" or ""))
        end
        L[#L+1]="Showing "..((pg-1)*per+1).."-"..((pg-1)*per+#rows).." of "..total.."."
    end
    tell_lines(c.a,L)
end
function H.people(c,page)
    local t,per=people(c.a),psize(c.a,TCAP)
    local pages=math.max(1,(#t+per-1)//per)
    page=math.min(math.max(page or 1,1),pages)
    local L={"Online characters (page "..page.."/"..pages..")"}
    if #t==0 then L[2]="No other characters are online."
    else
        L[2]="CHARACTER  NAME"
        for i=(page-1)*per+1,math.min(#t,page*per) do L[#L+1]=pad(istr(t[i].k.char),11)..t[i].k.name end
        L[#L+1]="Showing "..((page-1)*per+1).."-"..math.min(#t,page*per).." of "..#t.."."
    end
    tell_lines(c.a,L)
end

-- ---------------------------------------------------------------- typed commands
local HELP={
    "/room | Your private room in this map's room area",
    "/room list <mine|shared|visit> [page] | Your rooms, rooms shared with or inviting you, open rooms",
    "/room create | Create your room, or enter it",
    "/room enter <id> | Enter a room",
    "/room leave | Return to the world",
    "/room name <id> <name> | Rename a room",
    "/room status <id> <open|invite|locked> | Open: visitors while the owner is online; Invite: invited characters; Locked: private",
    "/room people [page] | Online characters and their numbers",
    "/room members <id> [page] | Room admins and invitations",
    "/room invite <id> [player] | Invite for this session (no player: the one you aim at)",
    "/room revoke <id> <character> | Withdraw an invitation",
    "/room admin <id> <character> <add|remove> | Permanent room admins (owner)",
    "/room transfer <id> <player> <keep|remove> | Offer ownership; keep or remove yourself as admin (owner)",
    "/room accept <id> <token> | Accept a room offered to you",
    "/room default <id> | Choose your default room",
    "/room reset <id> | Restore the starting furnishings while everyone is outside (owner)",
}
local ONEARG={enter=true,name=true,status=true,invite=true,revoke=true,default=true,reset=true}
local function typed(a,line)
    local c={a=a}
    local w=sf.split(trim(line)," ",3)
    local verb=string.lower(w[1] or "")
    if verb=="" or verb=="help" then return tell_lines(a,HELP) end
    if verb=="leave" then return H.leave(c) end
    local k,why=fresh(a)
    if not k then return say(c,why and M.later or M.auth,true) end
    c.k=k
    if not AREA then return say(c,M.noarea,true) end
    local x,y=w[2] or "",w[3] or ""
    if verb=="list" then
        local f=string.lower(x)
        local pg=uint(f)
        if pg or f=="" then f="mine" else pg=uint(trim(y)) end
        if not TITLE[f] then return say(c,"Usage: /room list <mine|shared|visit> [page].",true) end
        return H.list(c,f,pg or 1)
    elseif verb=="people" then return H.people(c,uint(x) or 1)
    elseif verb=="create" then return H.create(c)
    elseif verb=="members" then return H.members(c,x,uint(trim(y)) or 1)
    elseif verb=="accept" then return H.accept(c,x,sf.split(trim(y)," ",2)[1])
    elseif verb=="admin" or verb=="transfer" then
        local who,op=lastword(y)
        return H[verb](c,x,nil,who,op)
    elseif ONEARG[verb] then return H[verb](c,x,nil,y) end
    say(c,M.unknown,true)
end

-- ---------------------------------------------------------------- the area
local function claim()
    local list=hc(sf.areas)
    local pick
    if type(list)=="table" then
        for _,x in ipairs(list) do
            if type(x)=="table" and type(x.id)=="number" and (not pick or (x.ready and not pick.ready)) then pick=x end
        end
    end
    local was=AREA
    AREA,AREA_READY=nil,false
    -- the first ready area; one that is not ready yet is claimed too, so its doorways answer as
    -- soon as a director finishes them and /room create can say what is missing
    if pick then
        local ok=pick.mine or hc(sf.area_claim,pick.id,"Enter Room","Exit Room")
        if ok then
            AREA,AREA_READY=pick.id,pick.ready and true or false
            AREA_NAME=dtext(pick.name,NAME_MAX) or "Room"
        end
    end
    if AREA~=was then OWNED={} ADMOF={} end
    for _,v in pairs(VIEW) do if v.open then touch(v.actor) end end
end

-- ---------------------------------------------------------------- the window
-- client -> server, lines joined by "\n" (MAGIC first):
--   sync <gen> <mine|shared|visit> <page>      ppl <gen> <page>       bye
--   sel <gen> <room>                           mem <gen> <room> <page>
--   act <verb> <room> <version> <x> <y>        the verbs of H; x / y as the typed arguments,
--                                              targets as "@<actor>:<character>"
-- server -> client:
--   vw <gen> <avail> <inside> <default> <filter> <page> <pages> <total> <area name>
--      {<id>|<role>|<status>|<owner online>|<version>|<invited>|<name>|<owner>}
--   rm <gen> <id>|<role>|<status>|<version>|<inside>|<build>|<owner online>|<here>|<name>|<owner>
--      {i|<character>|<name>}   (or <id> 0: gone)
--   mb <gen> <room> <page> <pages> <total> {<character>|<name>}
--   pp <gen> <page> <pages> {<actor>|<character>|<name>}
--   say <bad|muted> <text>     of <room> <token> <name> <from>
-- avail 0 not logged in to an own character, 1 ready, 2 no area here, 3 area not finished.
-- Replies carry the generation of the request; a push after an action carries the last one the
-- window sent, so it is taken, and a late reply to an older request is not.
local function avail(k) if not k then return 0 end if not AREA then return 2 end if not AREA_READY then return 3 end return 1 end
local function push_view(p,v)
    local a=v.actor
    local k=K[a]
    local rows,pg,pages,total={},1,1,0
    if k and AREA then
        rows,pg,pages,total=page_rows(a,k,list_ids(a,k,v.filter),v.page,psize(a,WCAP))
        if not rows then TOUCH[a]=true return false end
    end
    v.page=pg
    local f={MAGIC,"vw",istr(v.gv),istr(avail(k)),istr(OCC[a] and OCC[a].room or 0),istr(k and AREA and def_room(k) or 0),
        v.filter,istr(pg),istr(pages),istr(total),AREA_NAME}
    for _,x in ipairs(rows) do
        local r=x.r
        f[#f+1]=istr(r.id).."|"..x.ro.."|"..r.status.."|"..(ON[r.owner] and "1" or "0").."|"..istr(r.ver).."|"..(x.inv and "1" or "0").."|"..r.name.."|"..name_of(r.owner)
    end
    send(p,table.concat(f,"\n"))
    return true
end
local function push_room(p,v)
    local a=v.actor
    local k=K[a]
    if not v.room or not k then return end
    local r=get_room(v.room)
    local ro=r and role(k.char,r)
    if r==nil or (r and ro==nil) then TOUCH[a]=true return end
    local f={MAGIC,"rm",istr(v.gr)}
    if not r then f[4]=istr(v.room).."|0"
    else
        local o=OCC[a]
        local inside=o and o.room==r.id
        f[4]=istr(r.id).."|"..ro.."|"..r.status.."|"..istr(r.ver).."|"..(inside and "1" or "0").."|"..((inside and o.build) and "1" or "0").."|"..
            (ON[r.owner] and "1" or "0").."|"..(r.area==AREA and "1" or "0").."|"..r.name.."|"..name_of(r.owner)
        if ro>0 then for _,x in ipairs(invitees(r.id)) do if #f<20 then f[#f+1]="i|"..istr(x.char).."|"..x.name end end end
    end
    send(p,table.concat(f,"\n"))
end
local function push_members(p,v)
    local a=v.actor
    local k=K[a]
    if not v.mroom or not k then return end
    local r=get_room(v.mroom)
    local ro=r and role(k.char,r)
    if r==nil or (r and ro==nil) then TOUCH[a]=true return end
    local f={MAGIC,"mb",istr(v.gm),istr(v.mroom),"1","1","0"}
    if r and ro>0 then
        local rows,pg,pages,total=admins_page(r,v.mpage,psize(a,SCAP))
        if not rows then TOUCH[a]=true return end
        v.mpage=pg
        f[5],f[6],f[7]=istr(pg),istr(pages),istr(total)
        for _,x in ipairs(rows) do f[#f+1]=istr(x.char).."|"..x.name end
    end
    send(p,table.concat(f,"\n"))
end
local function push_people(p,v)
    local a=v.actor
    if not K[a] then return end
    local t,per=people(a),psize(a,SCAP)
    local pages=math.max(1,(#t+per-1)//per)
    local pg=math.min(math.max(v.ppage or 1,1),pages)
    v.ppage=pg
    local f={MAGIC,"pp",istr(v.gp),istr(pg),istr(pages)}
    for i=(pg-1)*per+1,math.min(#t,pg*per) do f[#f+1]=t[i].a.."|"..istr(t[i].k.char).."|"..t[i].k.name end
    send(p,table.concat(f,"\n"))
end
-- every window whose player's state changed in this event gets it now (or at the next tick)
local function flush()
    for _,a in ipairs(keys(TOUCH)) do
        local p=PEER[a]
        local v=p and VIEW[p]
        if not v or not v.open then TOUCH[a]=nil
        elseif can(30,14) then
            TOUCH[a]=nil
            if push_view(p,v) then
                push_room(p,v)
                if v.mroom and v.mroom==v.room then push_members(p,v) end
            end
        else return end
    end
end
local function finish() if DIRTY then sweep() end flush() end
local function new_view(p)
    local a=hc(sf.actor_of,p)
    local v={actor=actor_shape(a) and a or nil,filter="mine",page=1,gv=0,gr=0,gm=0,gp=0,n=0}
    VIEW[p]=v
    if v.actor then PEER[v.actor]=p end
    return v
end
local FILTER={mine=true,shared=true,visit=true}
local GENMAX=2147483647
local P={}
function P.sync(c,v,f)
    local g=uint(f[3],GENMAX)
    if not g then return end
    v.gv,v.filter,v.page,v.open=g,FILTER[f[4]] and f[4] or "mine",uint(f[5],99999) or 1,true
    TOUCH[c.a]=nil
    push_view(c.p,v)
end
function P.sel(c,v,f)
    local g,id=uint(f[3],GENMAX),uint(f[4])
    if not g or not id or id<1 or not c.k then return end
    v.gr,v.room=g,id
    push_room(c.p,v)
end
function P.mem(c,v,f)
    local g,id=uint(f[3],GENMAX),uint(f[4])
    if not g or not id or id<1 or not c.k then return end
    v.gm,v.mroom,v.mpage=g,id,uint(f[5],99999) or 1
    push_members(c.p,v)
end
function P.ppl(c,v,f)
    local g=uint(f[3],GENMAX)
    if not g or not c.k then return end
    v.gp,v.ppage=g,uint(f[4],99999) or 1
    push_people(c.p,v)
end
function P.bye(c,v) v.open=false end
local ACT={enter=true,name=true,status=true,default=true,reset=true,invite=true,revoke=true,admin=true,transfer=true}
function P.act(c,v,f)
    local verb=f[3]
    if verb=="leave" then return H.leave(c) end
    if not c.k then return say(c,M.auth,true) end
    if not AREA then return say(c,M.noarea,true) end
    if verb=="create" then return H.create(c) end
    if verb=="accept" then return H.accept(c,f[4],f[6]) end
    if not ACT[verb] then return end
    local ver=nil
    if (f[5] or "")~="" then ver=uint(f[5]) or -1 end
    H[verb](c,f[4] or "",ver,f[6] or "",f[7] or "")
end

-- ---------------------------------------------------------------- the doorway
local function pick(c,filter,page)
    local ids=list_ids(c.a,c.k,filter)
    if not ids then return say(c,M.loading,true) end
    if #ids==0 then return say(c,M.empty,true) end
    local per=#ids>8 and 7 or 8
    local rows,pg,pages=page_rows(c.a,c.k,ids,page,per)
    if not rows then return say(c,M.loading,true) end
    local labels,list={}, {}
    for _,x in ipairs(rows) do
        local r=x.r
        labels[#labels+1]=dtext(r.name..(filter=="mine" and (" ["..ROLE[x.ro].."]") or (" - "..name_of(r.owner))),40) or "Room"
        list[#list+1]=r.id
    end
    if pages>1 then labels[#labels+1]="More..." end
    local ok,why=ask(c.a,"pick",dtext(TITLE[filter]..(pages>1 and (" "..pg.."/"..pages) or ""),32),labels,
        {id="pick",filter=filter,page=pg,pages=pages,ids=list,more=pages>1,n=#labels,ep=c.k.ep})
    if not ok and why~="rate" then say(c,why=="full" and M.prompt or M.noask,true) end
end
-- "Enter your room": none = create it, one = go in, more = choose (the native radial's doorown)
local function own(c)
    local o=owned(c.k.char)
    if not o then return say(c,M.loading,true) end
    if #o==0 then return H.create(c) end
    if #o==1 then
        local r=get_room(o[1])
        if r then return go(c,r) end
        return say(c,M.later,true)
    end
    pick(c,"mine",1)
end
local function door(c)
    local ok,why=ask(c.a,"door","Where would you like to go?",{"Enter your room","Shared / Invited rooms","Visit Another"},{id="door",ep=c.k.ep})
    -- "rate": pressed Use again too soon, or just after dismissing the last one: nothing to say
    if not ok and why~="rate" then say(c,why=="full" and M.prompt or M.noask,true) end
end

-- ---------------------------------------------------------------- the tick's housekeeping
local OCCN=0
local DELQ={}               -- character -> true: a deleted character's rows still to remove
-- character_deleted: its admin rows and its default go, as the native tables' trigger did (it
-- owned no room: the hold refuses that deletion). A batch at a time; the rest at the tick.
local function purge(ch)
    DELQ[ch]=true
    for i=#INV,1,-1 do if INV[i].gchar==ch then table.remove(INV,i) end end
    ADMOF[ch],DEF[ch],NAMES[ch]=nil,nil,nil
    while can(2,1,1) do
        local rows=rec_find("admin",{a=istr(ch)},{per=7})
        if type(rows)~="table" then return end
        local ops={}
        for _,w in ipairs(rows) do ops[#ops+1]={"del","admin",w.id} end
        if #rows==0 and ch<=IDMAX then ops[1]={"del","default",ch} end
        if #ops>0 and type(rec_batch(ops))~="table" then return end
        if #rows==0 then DELQ[ch]=nil return end
    end
end
-- after a start, the plugin's holds and instances are compared with its records, a few a tick:
-- a hold whose character owns no room is lifted (a VM that failed between a transfer and the
-- lift), an instance with no room record is deleted (one that failed between a creation and its
-- records). A page that lost entries is read again, so nothing shifts past unseen.
local RC={step="holds",page=1,list=nil,i=1,gone=0}
local function reconcile(max)
    while max>0 and RC.step~="done" do
        if not RC.list then
            if not can(3) then return end
            local list=hc(RC.step=="holds" and sf.holds or sf.instances,RC.page)
            if type(list)~="table" then return end
            if #list==0 then RC.step,RC.page=RC.step=="holds" and "instances" or "done",1
            else RC.list,RC.i,RC.gone=list,1,0 end
        elseif RC.i>#RC.list then
            if RC.gone==0 then RC.page=RC.page+1 end
            RC.list=nil
        else
            if not can(3,1) then return end
            local x=RC.list[RC.i]
            if RC.step=="holds" then
                if type(x)=="number" and x>=1 then
                    local rows,total=rec_find("room",{a=istr(x)},{per=1})
                    if type(rows)~="table" then return end
                    if total==0 and hc(sf.character_hold,x,nil) then RC.gone=RC.gone+1 end
                end
            elseif type(x)=="table" and type(x.id)=="number" and x.id>=1 then
                local r=get_room(x.id)
                if r==nil then return end
                -- "busy" (someone inside) leaves it for the next start; a record that is there but
                -- no longer decodes keeps its contents (an operator can repair or remove it)
                if r==false and not BAD[x.id] and hc(sf.instance_delete,x.id) then RC.gone=RC.gone+1 end
            end
            RC.i,max=RC.i+1,max-1
        end
    end
end
local function check_inside(max)
    local list=keys(OCC)
    for i=1,math.min(max,#list) do
        if not can(4) then return end
        OCCN=OCCN+1
        local a=list[(OCCN-1)%#list+1]
        local id,why=hc(sf.instance_of,a)
        if why==nil and (id==nil or (OCC[a] and id~=OCC[a].room)) then OCC[a]=nil touch(a) end
    end
end
local function do_holds(max)
    for _,char in ipairs(keys(HOLDQ)) do
        if max<=0 or not can(2,1) then return end
        max=max-1
        rehold(char,HOLDQ[char]=="lift")
    end
end
local function warm(max)
    for ch in pairs(ON) do
        if max<=0 or not can(3,3) then return end
        if not OWNED[ch] then owned(ch) max=max-1 end
        if not ADMOF[ch] then adminof(ch) max=max-1 end
        if DEF[ch]==nil then default_of(ch) max=max-1 end
    end
end

-- ---------------------------------------------------------------- load
sf.command_define("room","[list|create|enter|leave|name|status|invite|admin|...]","Your private room: create, enter, share and hand it on; /room lists all")
claim()

return {
    command=function(a,detail)
        begin()
        local f=sf.split(detail or ""," ",2)
        if f[1]=="room" and actor_shape(a) then typed(a,f[2] or "") end
        finish()
    end,
    message=function(p,payload)
        begin()
        local v=VIEW[p] or new_view(p)
        v.n=v.n+1
        if v.n>PEER_RATE or type(payload)~="string" or #payload>1024 then return end
        if not v.actor then
            local a=hc(sf.actor_of,p)
            if not actor_shape(a) then return end
            v.actor=a PEER[a]=p
        end
        local f=sf.split(payload,"\n",8)
        if f[1]~=MAGIC or not P[f[2]] then return end
        -- a refusal goes to the window while it is open, else to the console (a key bound to
        -- `plugin do my_room home` acts with the window closed)
        local c={a=v.actor,p=p,peer=(v.open or f[2]~="act") and p or nil}
        if f[2]~="bye" then c.k=fresh(v.actor) end
        P[f[2]](c,v,f)
        finish()
    end,
    connect=function(p) begin() new_view(p) end,
    disconnect=function(p)
        local v=VIEW[p]
        if v and v.actor and PEER[v.actor]==p then PEER[v.actor]=nil end
        VIEW[p]=nil
    end,
    link_use=function(a,detail)
        begin()
        local f=sf.split(detail or ""," ",3)
        local c={a=a,door=true}
        if AREA and uint(f[1] or "")==AREA then
            if f[3]=="in" then
                local ok=hc(sf.instance_leave,a)
                if ok then OCC[a]=nil LEAVE[a]=nil touch(a) else say(c,M.exit,true) end
            else
                c.k=fresh(a)
                if c.k then door(c) else say(c,M.auth,true) end
            end
        end
        finish()
    end,
    answer=function(a,detail)
        begin()
        local f=sf.split(detail or ""," ",3)
        local q,n=ASK[a],uint(f[2] or "",8)
        if q and q.id==f[1] and n then
            ASK[a]=nil
            local c={a=a,door=q.id~="xfer"}
            c.k=n>0 and fresh(a)
            if n==0 then
            elseif not c.k or c.k.ep~=q.ep then if not c.k then say(c,M.auth,true) end
            elseif not AREA then say(c,M.noarea,true)
            elseif q.id=="door" then
                if n==1 then own(c) elseif n==2 then pick(c,"shared",1) elseif n==3 then pick(c,"visit",1) end
            elseif q.id=="pick" then
                if q.more and n==q.n then pick(c,q.filter,q.page%q.pages+1)
                elseif q.ids[n] then
                    local r=get_room(q.ids[n])
                    if r then go(c,r) else say(c,r==false and M.gone or M.later,true) end
                end
            elseif q.id=="xfer" and n==1 then H.accept(c,istr(q.room),istr(q.token)) end
        end
        finish()
    end,
    -- a login, logout, switch or standing change, a rename, or the replay of everyone logged in
    -- when this VM starts: fresh() tells a new session (epoch, account or character) from a rename
    actor_identity=function(a)
        begin()
        fresh(a)
        touch(a)
        finish()
    end,
    actor_gone=function(a)
        begin()
        retire(a)
        local k=K[a]
        forget(a)
        OCC[a]=nil LEAVE[a]=nil TOUCH[a]=nil
        if k and not ON[k.char] then OWNED[k.char]=nil ADMOF[k.char]=nil DEF[k.char]=nil end
        DIRTY=true
        finish()
    end,
    character_deleted=function(_,detail)
        begin()
        local ch=uint(detail or "")
        if ch and ch>=1 then purge(ch) end
        finish()
    end,
    instance_left=function(a)
        begin()
        OCC[a]=nil LEAVE[a]=nil
        touch(a)
        finish()
    end,
    areas=function()
        begin()
        claim()
        finish()
    end,
    -- once a second: admissions first (the old per-frame check), then retries and upkeep
    tick=function()
        begin()
        for _,v in pairs(VIEW) do v.n=0 end
        sweep()
        for _,a in ipairs(keys(LEAVE)) do if can(4) then put_out(a) end end
        for t,o in pairs(OFFER) do if T>=o.exp then OFFER[t]=nil end end
        for _,ch in ipairs(keys(DELQ)) do if can(4,2,2) then purge(ch) end end
        check_inside(2)
        do_holds(4)
        if NROOM>ROOM_CACHE then ROOM,NROOM,OWNED={},0,{} end
        flush()
        warm(6)
        reconcile(4)
    end,
    shutdown=function() VIEW,PEER,TOUCH={}, {}, {} end,
}
