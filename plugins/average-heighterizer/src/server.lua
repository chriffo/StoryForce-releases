-- Average Heighterizer: the server half. A director who turns it on gets a random height for
-- the NPCs they place at the AHZ stop of their Scale dial, on a bell curve, so a crowd looks
-- individual.
--
-- THE SERVER STORES NOTHING. Each director's settings live on their own PC (the client half's
-- data store, profile scope: plugin-data/average_heighterizer/profile/settings.json, a file they
-- can share). The client sends them here (`sync`) when the server says hello on connect and after
-- every change; this half keeps them IN MEMORY for that peer until they leave, and uses them to
-- roll and to offer the AHZ stop. A director whose settings have not arrived is not rolled, and
-- /ahz on before then says so.
--
-- THE AHZ STOP. While a director's synced switch is on, sf.npc_scale_auto offers them an "AHZ"
-- stop on the in-world NPC Scale dial (96% 98% 100% AHZ 102% ...), and a fresh spawn starts on
-- it. Offered on every sync and again on identity (a permission change), withdrawn when the switch
-- goes off; the host withdraws it itself when the player's session with this plugin ends. A spawn
-- at the stop arrives as npc_spawned scale "auto".
--
-- WHEN IT ROLLS: only as an NPC is placed, never afterwards. npc_spawned(npc, "<source> <scale>
-- <type> <model> <spawner>") with source typed, panel or cast (the three whose spawner the host
-- makes the ACTING actor, for this NPC's npc.style only), from a spawner who is acting now, has a
-- peer with synced settings and may use the NPC tools (sf.actor_can "npc"), and with scale
--   "auto"     our AHZ stop on the spawner's dial (clicked, or `auto` typed in /npc spawn's scale
--              slot while it is offered): rolled. The host says `auto` only to the plugin whose
--              stop it is; a typed `auto` with no stop offered (the switch off) arrives as
--              "default", so it is not rolled.
--   "default"  no scale given to a typed or cast spawn: rolled while the switch is on. A panel
--              spawn at 100 also reads "default", but the panel has its own AHZ stop, so a
--              director who wheeled to 100% gets 100%. An `auto` spawn at ANOTHER plugin's stop
--              also reads "default" here, with nobody acting: never rolled (that NPC is theirs).
-- Never for trigger, scene, prop or other spawns, never for a vehicle (scale "-"), never a typed
-- number (a typed 100 is a choice). The plugin never restyles NPCs that are already in the world,
-- and makes one npc.style call an event (the setters' own budget is 16).
--
-- THE CURVE. mean + spread * z, z the sum of four uniforms rescaled to unit variance (the sandbox
-- has no math.log or math.sqrt for Box-Muller), clamped to shortest..tallest and rounded to a
-- whole percent, then to the SERVER'S RANGE (sf.scale_range: the operator's sf_minselfsetscale ..
-- sf_maxselfsetscale). The settings themselves are never changed by it: a director's file keeps
-- its values from server to server. Advanced mode: an NPC wearing a model with its own row (keyed
-- by the model folder, "chewbacca" for any chewbacca skin) uses that row; any other the general
-- values.
--
-- The models placed on this map (by anyone, scenes and triggers included; vehicles never) are
-- listed in the window to players who may use the NPC tools only (they can spoil a scene).
--
-- Rules kept (sfp_runtime.h): every host argument is built here or came from the host; a refusal
-- is false / nil plus a reason and changes nothing; this script counts its own host calls and
-- stays under LIMIT of the 64. sf.tell text is ABILITY TEXT (no ^, double quote or backslash):
-- the host adds its own branded prefix, so these lines carry no colour codes.

local MAGIC="AHZ1"          -- first line of every window message, both directions
local LABEL="AHZ"           -- the Scale dial's stop
local LIMIT=60              -- host calls this script allows itself per event (of 64)
local SCALE_LO,SCALE_HI=25,400
local SPREAD_MAX=40
local MODELS_MAX=24         -- model rows a sync may carry
local SEEN_SEND=24          -- placed models sent to the window
local SEEN_MAX=512          -- NPC handles remembered for the window's model list
local PANEL_RATE=10         -- window messages one peer may send a second

-- ---------------------------------------------------------------- state
local cfg={}                -- peer -> the settings its client last synced (memory only)
local seen={}               -- npc handle -> model: the NPCs placed this map (no vehicles) this VM heard of
local nseen=0
local sent={}               -- peer -> window messages this second

-- per event
local used,tells=0,0
local function begin() used,tells=0,0 end
local function room(n) return used+(n or 1)<=LIMIT end
local function hc(f,...) used=used+1;return f(...) end

-- ---------------------------------------------------------------- text
-- a canonical decimal 0..max (no sign, no leading zero), else nil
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
-- a model folder: [a-z0-9_.-]{1,63}, not starting with a dot, no ".." (SFP_ValidNpcModel's rule
-- for one segment)
local function model_ok(s)
    if type(s)~="string" or #s<1 or #s>63 or string.byte(s,1)==46 then return false end
    for i=1,#s do
        local b=string.byte(s,i)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57) or b==95 or b==45 or b==46) then return false end
        if b==46 and string.byte(s,i+1)==46 then return false end
    end
    return true
end
-- "chewbacca/default" or "Chewbacca" -> "chewbacca"; nil when it is no model folder
local function model_key(s)
    if type(s)~="string" then return nil end
    for i=1,#s do
        if string.byte(s,i)==47 then s=string.sub(s,1,i-1);break end
    end
    s=string.lower(s)
    if model_ok(s) then return s end
    return nil
end
local function within(v,lo,hi) return math.max(lo,math.min(hi,v)) end

-- ---------------------------------------------------------------- the server's range
-- lo, hi: the scales this server lets a player give themselves (sf.scale_range), the bounds of
-- every height this plugin gives. One host call; the whole range if it cannot say.
local function range()
    if not room() then return SCALE_LO,SCALE_HI end
    local lo,hi=hc(sf.scale_range)
    if type(lo)~="number" or type(hi)~="number" then return SCALE_LO,SCALE_HI end
    return lo,hi
end

-- ---------------------------------------------------------------- the synced settings
-- "<mean> <spread> <min> <max>" words a..d -> mean, spread, min, max | nil
local function four(a,b,c,d)
    local mean,spread,lo,hi=uint(a,SCALE_HI),uint(b,SPREAD_MAX),uint(c,SCALE_HI),uint(d,SCALE_HI)
    if not mean or not spread or not lo or not hi then return nil end
    if mean<SCALE_LO or lo<SCALE_LO or hi<lo then return nil end
    return mean,spread,lo,hi
end
-- a sync's lines: {"<on> <s|a> <mean> <spread> <min> <max>", "<model> <mean> <spread> <min> <max>", ...}
-- -> settings | nil (anything malformed refuses the whole sync)
local function parse(lines)
    if #lines<1 or #lines>1+MODELS_MAX then return nil end
    local g=sf.split(lines[1]," ",7)
    if #g~=6 or (g[1]~="0" and g[1]~="1") or (g[2]~="s" and g[2]~="a") then return nil end
    local mean,spread,lo,hi=four(g[3],g[4],g[5],g[6])
    if not mean then return nil end
    local s={on=g[1]=="1",mode=g[2]=="a" and "advanced" or "simple",mean=mean,spread=spread,min=lo,max=hi,models={},n=0}
    for k=2,#lines do
        local p=sf.split(lines[k]," ",6)
        if #p~=5 or not model_ok(p[1]) or s.models[p[1]] then return nil end
        local m,sp,a,b=four(p[2],p[3],p[4],p[5])
        if not m then return nil end
        s.models[p[1]]={mean=m,spread=sp,min=a,max=b};s.n=s.n+1
    end
    return s
end

-- ---------------------------------------------------------------- the AHZ stop
-- the director's dial: the stop while their synced switch is on, none otherwise (withdrawing an
-- offer that is not ours, or none at all, answers "none" and changes nothing)
local function offer(actor,on)
    if actor and room() then hc(sf.npc_scale_auto,actor,on and LABEL or nil) end
end

-- ---------------------------------------------------------------- the curve
-- z ~ N(0,1), near enough: four uniforms on (0,1) sum to mean 2, variance 1/3
local function z()
    local sum=0
    for _=1,4 do sum=sum+(sf.random(1000000)-0.5)/1000000 end
    return (sum-2)*1.7320508075688772
end
local function roll(s,m,lo,hi)
    local mean,spread,a,b=s.mean,s.spread,s.min,s.max
    if s.mode=="advanced" and m and s.models[m] then
        local r=s.models[m]
        mean,spread,a,b=r.mean,r.spread,r.min,r.max
    end
    local n=mean
    if spread>0 then n=mean+spread*z() end
    if n<a then n=a end
    if n>b then n=b end
    return within(within(math.floor(n+0.5),lo,hi),SCALE_LO,SCALE_HI)
end

-- ---------------------------------------------------------------- models in the world
local function note_seen(npc,m)
    if not model_ok(m) then return end
    if seen[npc]==nil then
        if nseen>=SEEN_MAX then seen={};nseen=0 end
        nseen=nseen+1
    end
    seen[npc]=m
end
local function forget_seen(npc)
    if seen[npc]~=nil then seen[npc]=nil;nseen=nseen-1 end
end
-- the placed models, sorted, at most SEEN_SEND (the sandbox has no table.sort)
local function seen_list()
    local have,list={}, {}
    for _,m in pairs(seen) do if not have[m] then have[m]=true;list[#list+1]=m end end
    for i=2,#list do
        local x,j=list[i],i-1
        while j>=1 and list[j]>x do list[j+1]=list[j];j=j-1 end
        list[j+1]=x
    end
    while #list>SEEN_SEND do list[#list]=nil end
    return list
end

-- ---------------------------------------------------------------- window wire
-- server -> client, lines joined by "\n":
--   AHZ1 hello <lo> <hi> <director 0|1> {<placed model>}   please sync: on connect, and the answer
--                                                          to get while this half holds nothing
--                                                          for the peer (a lost sync recovers when
--                                                          the window opens)
--   AHZ1 range <lo> <hi> <director 0|1> {<placed model>}   the answer to get and to every sync
--                                                          (placed models only when director 1)
--   AHZ1 switch <0|1>                                      /ahz on | off typed: save it and sync
-- client -> server:
--   AHZ1 get
--   AHZ1 sync "<on> <s|a> <mean> <spread> <min> <max>" {"<model> <mean> <spread> <min> <max>"}
local function info(peer,verb,actor)
    if not room(3) then return end
    local lo,hi=range()
    local dir=actor and hc(sf.actor_can,actor,"npc") and "1" or "0"
    local f={MAGIC,verb,lo.." "..hi.." "..dir}
    if dir=="1" then for _,m in ipairs(seen_list()) do f[#f+1]=m end end
    hc(sf.send_to,peer,table.concat(f,"\n"))
end

-- ---------------------------------------------------------------- replies
local function tell(actor,text)
    if tells<4 and room() then tells=tells+1;hc(sf.tell,actor,text) end
end
local NODIR="Average Heighterizer is a director tool: it needs the NPC tools permission."
local INSTALL="Average Heighterizer needs installing and enabling on your game first (Settings, Plugins)."
local NOSYNC="Your Average Heighterizer settings have not reached the server yet. Open its window (Settings, Plugins)."
local NOSYNC_ON="Your Average Heighterizer settings have not reached the server yet, so nothing is rolled until they do. Open its window (Settings, Plugins)."

-- the heights of a settings table, in one sentence
local function heights(s,lo,hi)
    local general="average "..s.mean..", spread "..s.spread..", "..s.min.." to "..s.max
    local server=" This server allows "..lo.." to "..hi.."."
    if s.mode=="advanced" then
        return "Advanced: "..s.n.." model"..(s.n==1 and " has its" or "s have their").." own height, the rest "..general.."."..server
    end
    return "Every NPC: "..general.."."..server
end

local HELP={
    "/ahz on, /ahz off: your NPC Scale dial gets an AHZ stop, a random height as each NPC is placed, or not.",
    "/ahz status: your settings. Set the heights in the Average Heighterizer window: Settings, Plugins.",
}

-- /ahz ... typed by actor
local function typed(actor,line)
    local f=sf.split(trim(line)," ",3)
    local verb=string.lower(f[1] or "")
    if verb=="" then verb="help" end
    if verb~="help" and verb~="on" and verb~="off" and verb~="status" then
        tell(actor,"Unknown: /ahz "..(model_ok(verb) and verb or "?")..". /ahz lists the commands.")
        return
    end
    if not hc(sf.actor_can,actor,"npc") then tell(actor,NODIR);return end
    local peer=hc(sf.actor_peer,actor)
    if verb=="help" then
        if room() and tells<4 then tells=tells+1;hc(sf.tell_lines,actor,HELP) end
        if not peer then tell(actor,INSTALL) end
        return
    end
    if not peer then tell(actor,INSTALL);return end
    local s=cfg[peer]
    if verb=="status" then
        if not s then tell(actor,NOSYNC);return end
        local lo,hi=range()
        tell(actor,(s.on and "On. " or "Off. ")..heights(s,lo,hi))
        return
    end
    -- on / off: the switch is the client's to keep; it saves it and syncs, which offers the stop
    local on=verb=="on"
    if room() then hc(sf.send_to,peer,MAGIC.."\nswitch\n"..(on and "1" or "0")) end
    if on and not s then tell(actor,NOSYNC_ON);return end   -- the stop comes with the sync
    if s then s.on=on end
    offer(actor,on)
    tell(actor,on and "On: your NPC Scale dial starts at AHZ, a random height as each NPC is placed."
        or "Off: the NPCs you spawn keep the scale they are given.")
end

-- ---------------------------------------------------------------- load
sf.command_define("ahz","[on|off|status]","Random heights for the NPCs you place (directors)")

local ROLLS={typed=true,panel=true,cast=true}

return {
    -- /ahz ... typed: the acting actor is the typist
    command=function(actor,detail)
        begin()
        local f=sf.split(detail," ",2)
        if f[1]~="ahz" then return end
        typed(actor,f[2] or "")
    end,
    -- the director's client: "AHZ1\nget" or "AHZ1\nsync\n<general>\n<rows>"; the sender acts
    message=function(peer,payload)
        begin()
        local f=sf.split(payload,"\n",3+MODELS_MAX+1)
        if f[1]~=MAGIC then return end
        local n=(sent[peer] or 0)+1
        sent[peer]=n
        if n>PANEL_RATE then return end
        local actor=hc(sf.acting)
        if not actor then return end
        if f[2]=="get" and #f==2 then info(peer,cfg[peer] and "range" or "hello",actor);return end
        if f[2]~="sync" then return end
        local lines={}
        for k=3,#f do lines[#lines+1]=f[k] end
        local s=parse(lines)
        if not s then return end
        cfg[peer]=s
        offer(actor,s.on)   -- a non-director's offer is refused by the host ("denied"): nothing shown
        info(peer,"range",actor)
    end,
    -- a director-placed NPC came into the world: the one moment it may be given a height
    npc_spawned=function(npc,detail)
        begin()
        local w=sf.split(detail," ",6)
        local source,scale,model,spawner=w[1],w[2],w[4],w[5]
        if scale=="-" then return end   -- a vehicle: never rolled, so never listed either
        -- the model folder it wears now (the type's own when none was asked for)
        local inf=hc(sf.actor_info,npc)
        local m=type(inf)=="table" and model_key(inf.model) or nil
        if not m and model~="-" then m=model_key(model) end
        if m then note_seen(npc,m) end
        if not ROLLS[source] or spawner=="-" then return end
        if scale~="auto" and not (scale=="default" and source~="panel") then return end
        -- nobody acts for an `auto` spawn at another plugin's stop (heard here as default)
        local actor=hc(sf.acting)
        if not actor or actor~=spawner then return end
        local peer=hc(sf.actor_peer,actor)
        local s=peer and cfg[peer]
        if not s or (scale=="default" and not s.on) then return end
        if not hc(sf.actor_can,actor,"npc") then return end
        local lo,hi=range()
        hc(sf.npc_scale,npc,roll(s,m,lo,hi))
    end,
    npc_gone=function(npc,reason) forget_seen(npc) end,
    -- a director arrives: ask their client for its settings
    connect=function(peer,name)
        sent[peer]=0;cfg[peer]=nil;begin()
        info(peer,"hello",hc(sf.actor_of,peer))
    end,
    -- who they are changed (a permission, a login): the stop follows the synced switch
    identity=function(peer)
        begin()
        local actor=hc(sf.actor_of,peer)
        if not actor then return end
        local s=cfg[peer]
        if not s then info(peer,"hello",actor);return end
        offer(actor,s.on)
        info(peer,"range",actor)
    end,
    -- the host withdraws this plugin's stop itself as the session ends
    disconnect=function(peer) sent[peer]=nil;cfg[peer]=nil end,
    tick=function() sent={} end,
    shutdown=function() seen={};nseen=0;cfg={} end,
}
