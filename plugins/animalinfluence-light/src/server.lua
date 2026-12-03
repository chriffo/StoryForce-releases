-- Animal Influence and Force Light: the server half. Two light-side Force powers that any
-- player buys with XP in ESC > Force > MORE POWERS, selects in the force cycle and fires with
-- the use-force key. Everything here runs through ACTOR handles ("a<entnum>_<serial>"), never
-- through a plugin session, so a player who never installed the package uses both powers too.
-- The client half (client.lua) is only a help window.
--
-- Rules this script keeps (sfp_runtime.h, PLUGIN POWERS):
--   * every argument is built from constants or from what the host itself handed us, so no call
--     can be malformed (a malformed argument would fail the plugin for everyone);
--   * a refusal comes back as false/nil plus a reason word and has no side effect, so every
--     result that matters is checked and an ignored one is cosmetic (a cast, a chip, a burst);
--   * per event: at most 8 fx attach/update calls, 4 bursts, 8 chip calls, 8 tells, 16 npc.mood
--     calls, 64 host calls;
--   * host events (npc_calm, possess_end, ability_end, ability_level) arrive AFTER the event
--     that caused them returns, so a handler checks they still belong to what it tracks (the
--     calm token, the link table, the host's own ability state) before tearing anything down.
--
-- What the HOST does for us since 0.4.0 (ability_define's options, so the numbers live once,
-- here, and nothing in the script can drift from what the player's HUD shows):
--   * need=   refuses a use while the pool is below the rank's Force (the select bar fades the icon);
--   * target= finds the animal under the crosshair itself (an NPC tagged animal, alive, within
--             the rank's range=) and hands its handle to ability_use; nothing there, no event;
--   * sound=  plays the cast sound at the caster on every accepted use.

-- 0.4.1: the light hand is an emote cast ("emote:hold2"), and a player may lower either power on
-- MORE POWERS: every level the host hands us is the rank in use.
-- 0.5.0: Force Light's higher ranks add moving orbs around the caster (fx.attach's orbit= and
-- roam=): rank 2 a lit ring circling them, rank 3 also explorers that seek the room's open space.
-- 0.5.1: the ring leans (tilt=), so its orbs rise and fall as they circle; at rank 3 the ring's
-- orbs become the explorers (no ring), and the hand's light grows to keep the caster as lit.
-- 0.5.2: brighter hands, light 380 at ranks 1 and 2 and 580 at rank 3.
-- 0.5.3: every light at least 380: the ring orbs and the explorers 380 too.
-- 0.5.4: the Animal Influence link reaches twice as far, 4096 units.
-- 0.5.5: the rank 2 ring wanders (wander=): each orb's speed, place on the ring, radius, lean and
-- height drift on their own, so it no longer circles predictably; and the ring burns at half the
-- colour (RING_COLOR): half its light, half its glow. Rank 3 and the hands are unchanged.
-- 0.5.6: a rank 1 or 2 press no longer shortens (or pays again for) a calm this plugin keeps until
-- hurt, and a calm checks the caster's pool before it touches the animal (ability_use is queued).
if not sf.ability_state then
    error("Animal Influence and Force Light 1.0.0 needs a newer StoryForce server")
end

local ANIMAL="animal_influence"
local LIGHT="force_light"

-- ---------------------------------------------------------------- prices (operator tunable)
-- XP per rank, priced against the stock powers' 1-3 steps (bg_misc.c sfForcePowerCostLow):
-- Animal Influence sits with Mind Trick (10/25/45), Force Light with Sight and Jump (5/10/20).
-- An operator overrides them with `sf_plugin set animalinfluence_light animal_influence_costs
-- 10,25,45` (and force_light_costs). Read once, while loading: a changed price takes effect on
-- the next map or `sf_plugin reload`, because sf.ability_define may only run now.
local DEFAULT_COSTS={[ANIMAL]={10,25,45},[LIGHT]={5,10,20}}

-- a canonical decimal 0..max (no sign, no leading zero, no spaces), else nil
local function uint(s,max)
    if type(s)~="string" or #s<1 or #s>7 then return nil end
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

-- "a,b,c" from the operator, or the default when unset or not exactly three valid prices
local function costs(id)
    local v=sf.config(id.."_costs")
    if type(v)=="string" then
        local f=sf.split(v,",",4)
        if #f==3 then
            local a,b,c=uint(f[1],100000),uint(f[2],100000),uint(f[3],100000)
            if a and b and c then return a..","..b..","..c end
        end
    end
    local d=DEFAULT_COSTS[id]
    return d[1]..","..d[2]..","..d[3]
end

-- ---------------------------------------------------------------- tuning (stated once)
local REACH={768,1024,1280}          -- target= range by rank
local CALM_FORCE={10,15,15}          -- need= and the Force spent to calm, by rank
local CALM_SECS=10                   -- rank 1 calm; rank 2 and 3 calm until hurt (0)
local CALM_COOLDOWN={3000,5000,5000} -- ms
local CALM_COLOR="a8e6b0"            -- soft green
local REACH_MS=700                   -- the open hand toward the creature (the host plays it once)
local LINK_FORCE=20                  -- Force the host takes as the link opens (rank 3)
local LINK_DRAIN=3                   -- Force per second while linked
local LINK_RANGE=4096                -- most the animal may stray from the caster's body (0.5.4: was 2048; the host's maximum)
local LINK_COOLDOWN=10000            -- ms after a link ends, however it ends
local LINK_COLOR="8fc8ff"            -- pale blue
local TRANCE_MS=600000               -- the caster kneels until the link ends (cleared then)
local LIGHT_POSE="emote:hold2"       -- the light hand: the host's own curated `hold2` emote pose
local LIGHT_POSE_MS=600000           -- ...held this long at most
local LIGHT_COLOR="dce9ff"           -- soft white-blue
-- 0.5.5: the ring's own colour, LIGHT_COLOR at half strength. An effect's light is exactly a placed
-- light of its radius in its colour (one dlight at full colour, and the sprite is tinted by that same
-- colour), so half the colour halves both the light each ring orb casts and its glow (the orb's halo
-- and body; only its small hot centre, which the game runs toward white, dims less, by about a fifth).
-- The ring's radius stays 380, and every other effect keeps LIGHT_COLOR.
local RING_COLOR="6e7480"
-- The orb in the hand (orb size, light radius) and the moving orbs about the chest, each casting
-- its own light, so the light and its shadows sweep the room instead of one big lamp flattening it:
--   ring   rank 2: three small orbs circling the caster (orbit radius, degrees a second), the
--                  ring leaning `tilt` degrees so each orb rises and falls as it goes round (0.5.1),
--                  and `wander` (0..100) loosening it so each orb's speed, place on the ring,
--                  radius, lean and height drift on their own (0.5.5: 60, plainly unpredictable
--                  and still a ring round the body)
--   roam   rank 3: the ring's three orbs turned explorers, flying off to the open, unlit parts of
--                  the room within that many units of the caster and following them as they move
--                  (units a second); there is no ring at rank 3 (0.5.1)
local LIGHT_HAND={size=6,light=380}
-- 0.5.1: rank 3's hand. The ring's three lit orbs close round the chest were most of the light on
-- the caster and the floor and walls near them at rank 2; at rank 3 they have flown off, so the
-- hand alone carries that light (one value). 0.5.2: the owner set the hand 380 at ranks 1-2, 580 at 3.
local LIGHT_HAND3={size=8,light=580}
local LIGHT_RING={orbit=40,count=3,speed=100,tilt=40,wander=60,size=3,light=380}
local LIGHT_ROAM={roam=900,count=3,speed=140,size=4,light=380}
-- rank -> Force per second, the hand, and which moving orbs it adds
local LIGHT_RANK={{drain=1,hand=LIGHT_HAND},{drain=2,hand=LIGHT_HAND,ring=true},{drain=3,hand=LIGHT_HAND3,roam=true}}
local LIGHT_START_SECS=5             -- need=: the pool must hold this many seconds of drain to light it
-- Effects never outlive the plugin's attention: an until-hurt calm's aura lives AURA_SECS and the
-- tick renews it only while a player is within AURA_SEEN of the animal, so calmed animals nobody
-- is near give their effect back; the link's two effects live LINK_FX_SECS and the tick renews
-- them every LINK_RENEW ticks while it lasts.
local AURA_SECS=20
local AURA_SEEN=1536
local LINK_FX_SECS=120
local LINK_RENEW=60
local SHUTDOWN_ENDS=48               -- until-hurt calms ended by `shutdown` (64 host calls an event)

local function csv(t) return table.concat(t,",") end
local function light_need()
    local n={}
    for r=1,#LIGHT_RANK do n[r]=LIGHT_RANK[r].drain*LIGHT_START_SECS end
    return n
end

-- Each power's icon is a cell of this package's own atlas (art=, code/art/gen_atlas.py): players
-- who have the package see it, everyone else the host icon named by icon=. A define refused
-- "unknown" (a package without the atlas) is made again without art=.
local function define(id,name,opts,art,desc)
    local ok,why=sf.ability_define(id,"force",name,costs(id),opts.." art="..art,desc)
    if ok or why~="unknown" then return end
    sf.ability_define(id,"force",name,costs(id),opts,desc)
end

define(ANIMAL,"Animal Influence","side=light use=press icon=beast sound=cast_soft need="..csv(CALM_FORCE)..
    " target=npc range="..csv(REACH).." tag=animal","animal_influence",
    "Calm the animal you aim at for a while, then until it is hurt; at rank 3 share a calmed one's mind and move it.")
define(LIGHT,"Force Light","side=light use=toggle icon=light sound=chime_once need="..csv(light_need()),"force_light",
    "A soft light in your hand; rank 2 adds lights circling you, rank 3 sends them to seek the dark. Drains Force while lit.")

-- The switch motions: what the force select bar's centre icon does when the power is selected
-- (x/y fractions of the icon, scale, degrees, alpha; layer 0 the icon, layer 1 an echo behind it).
-- Force Light kindles: a dim spark that catches, dips and flares, with a ring of light breaking
-- outward. Animal Influence approaches: the paw settles in low and wide, rises, sways and rests,
-- with a soft echo. Cosmetic: a refusal is ignored.
sf.ability_motion(LIGHT,520,"out",
    "0,0,0,.80,.80,0,.10;.20,0,0,.93,.93,0,.62;.33,0,0,.90,.90,0,.28;.64,0,0,1.07,1.07,0,1;1,0,0,1,1,0,1",
    "0,0,0,1,1,0,0;.33,0,0,1,1,0,0;.42,0,0,1.06,1.06,0,.55;1,0,0,1.95,1.95,0,0")
sf.ability_motion(ANIMAL,600,"inout",
    "0,0,.12,1.10,.80,0,.55;.34,0,-.04,.98,1.04,-8,1;.62,0,0,1,1,5,1;.82,0,0,1,1,-2,1;1,0,0,1,1,0,1",
    "0,0,0,1,1,0,0;.40,0,0,1,1,0,.42;1,0,0,1.75,1.75,0,0")

-- HUD chip slots (four per player for this plugin). Slot 1 was the "Force Light" chip until
-- 0.3.0: the HUD's active-power row shows a lit Force Light itself now.
local CHIP_LINK=2                    -- "Animal link" while linked
local CHIP_FORCE=3                   -- "Force {force}": the host fills in the caster's OWN pool,
                                     -- live, on the player's client (the HUD bar is the animal's)

-- ---------------------------------------------------------------- state, by handle
local calm={}    -- npc actor -> {token=<sf.npc_calm's>, fx=<aura handle or false>, hurt=<until hurt>, secs=}
local link={}    -- caster actor -> {npc=, fx_npc=, fx_self=, renew=<tick>, secs=}
local light={}   -- caster actor -> {fx=<hand>, ring=<or nil>, roam=<or nil>}  (whether it is ON is the host's: sf.ability_state)
local SWEEP=16   -- links the tick checks for a stale caster (one host call each, two more to clear or renew)
local CALM_SWEEP=3 -- calms the tick checks (at most four host calls each): 16 * 3 + 3 * 4 = 60 of 64
local turn=0     -- where the next tick starts in the list of links
local cturn=0    -- ...and in the list of calms
local clock=0    -- ticks since the plugin started (one a second)

-- what a refusal reason means to the player (never shown raw)
local WHY={
    rate="Too soon. Try again in a moment.",
    denied="You cannot do that right now.",
    unavailable="This server does not allow that.",
    full="Too many Force effects are active right now. Try again shortly.",
    none="Your target is no longer there.",
}
local function why_text(why) return WHY[why] or "It did not take hold." end
-- sf.npc_possess's third return, the detail of a "denied"
local LINK_WHY={
    force="You need "..LINK_FORCE.." Force to share a creature's mind.",
    range="That creature is too far from you to share its mind.",
    busy="You cannot reach for another mind right now.",
    instance="No mind can be shared here.",
    scripted="That creature's mind is bound to something else.",
    unsupported="That creature's mind cannot be shared.",
    dead="That creature is beyond your reach.",
    self="You already share that mind.",
}

-- one console line to the player; the host adds the prefix and rates it (4 a second).
-- sf.tell is allowed under ability.define (and ui.chip, which this plugin also holds).
local function tell(actor,text) sf.tell(actor,text) end

-- "<id> <level>" or "<id> <level> <target>" (the host checked the shape; checked again because it is cheap)
local function id_level(detail)
    local f=sf.split(detail," ",4)
    if #f~=2 and #f~=3 then return nil end
    return f[1],uint(f[2],5),f[3]
end

local function rank3(n) if n<1 then return 1 elseif n>3 then return 3 end return n end

local function fx_clear(h) if h then sf.fx_clear(h) end end

-- ---------------------------------------------------------------- Force Light
local function light_spec(s)
    return "at=hand_r sprite=orb size="..s.size.." light="..s.light.." color="..LIGHT_COLOR.." efx=hand_haze sound=hum_soft pulse=12"
end
-- the moving orbs: each one is an orb sprite with its own light; one effect (one of the host's
-- four per caster) however many orbs it holds
local function ring_spec()
    local s=LIGHT_RING
    return "at=chest orbit="..s.orbit.." count="..s.count.." speed="..s.speed.." tilt="..s.tilt.." wander="..s.wander..
        " sprite=orb size="..s.size.." light="..s.light.." color="..RING_COLOR.." pulse=12"
end
local function roam_spec()
    local s=LIGHT_ROAM
    return "at=chest roam="..s.roam.." count="..s.count.." speed="..s.speed.." sprite=orb size="..s.size..
        " light="..s.light.." color="..LIGHT_COLOR.." pulse=12"
end

-- every effect of a caster's light: the hand, the ring, the explorers (whichever the rank lit)
local function light_clear(l)
    if l then fx_clear(l.fx);fx_clear(l.ring);fx_clear(l.roam) end
end

-- byHost: the host already ended it (ability_end), so do not call ability_off
local function light_off(actor,byHost)
    local l=light[actor]
    light[actor]=nil
    if not byHost then sf.ability_off(actor,LIGHT) end
    light_clear(l)
    if not link[actor] then sf.actor_cast(actor) end   -- while linked the pose is the trance's
end

-- the host has checked need= (five seconds of the rank's drain) before this event
local function light_on(actor,r)
    if light[actor] then light_clear(light[actor]);light[actor]=nil end   -- a late end not yet delivered
    local rank=LIGHT_RANK[r]
    local ok,why=sf.ability_on(actor,LIGHT,rank.drain)
    if not ok then tell(actor,"The light will not come. "..why_text(why));return end
    local fx,fwhy=sf.fx_attach(actor,light_spec(rank.hand))
    if not fx then
        sf.ability_off(actor,LIGHT)
        tell(actor,"The light will not form. "..why_text(fwhy))
        return
    end
    -- the moving orbs are the rank's extra: one the host has no room for ("full": too many effects
    -- on the server or from this plugin) is simply left out, and the hand's light stays lit
    local l={fx=fx}
    if rank.ring then l.ring=sf.fx_attach(actor,ring_spec()) or nil end
    if rank.roam then l.roam=sf.fx_attach(actor,roam_spec()) or nil end
    light[actor]=l
    sf.actor_cast(actor,LIGHT_POSE,LIGHT_POSE_MS)   -- refused while emoting or riding: the light still follows the hand
end

-- ---------------------------------------------------------------- Animal Influence
local function calm_drop(npc)
    local c=calm[npc]
    calm[npc]=nil
    if c then fx_clear(c.fx) end
end

-- the calm aura; a timed calm's lives as long as the calm, an until-hurt one's AURA_SECS (renewed)
local function calm_spec(motes,secs)
    return "aura=calm"..(motes and " efx=calm_motes" or "").." color="..CALM_COLOR.." secs="..secs
end

-- remember a calm by the token sf.npc_calm answered, with its aura
local function calm_keep(npc,token,hurt,motes,secs)
    calm_drop(npc)                     -- one aura per creature: a refresh replaces the old one
    calm[npc]={token=token,fx=sf.fx_attach(npc,calm_spec(motes,secs)) or false,hurt=hurt,motes=motes,secs=secs}
end

-- the host has checked need= (CALM_FORCE) and found the animal (target=) before this event
local function calm_it(actor,npc,r,untilHurt,wasCalm)
    local need=CALM_FORCE[r]
    -- 0.5.6: the host QUEUES ability_use, so the pool it checked at the press may have dropped by
    -- now; and sf.npc_calm on a calm animal rewrites its timer at once. Check the pool first, in
    -- this same event, so a press that cannot pay never touches the calm.
    local me=sf.actor_info(actor)
    if not me or me.force<need then tell(actor,"You need "..need.." Force to calm a creature.");return end
    local ok,token=sf.npc_calm(npc,untilHurt and 0 or CALM_SECS)
    if not ok then tell(actor,"The creature does not answer. "..why_text(token));return end
    -- a backstop (the pool was checked above, in this event): a refused spend takes back a calm
    -- this press began; a refreshed earlier one cannot be taken back without ending it
    if not sf.force_spend(actor,need) then
        if not wasCalm then sf.npc_calm_end(npc) end
        tell(actor,"You need "..need.." Force to calm a creature.")
        return
    end
    sf.actor_cast(actor,"reach",REACH_MS)   -- an open hand held out to the creature's mind
    sf.fx_burst(npc,"efx=ring_out color="..CALM_COLOR.." size=16")   -- one ring as the calm takes
    calm_keep(npc,token,untilHurt,true,untilHurt and AURA_SECS or CALM_SECS)
    sf.ability_cooldown(actor,ANIMAL,CALM_COOLDOWN[r])
end

local function possess(actor,npc)
    -- the host takes LINK_FORCE only if the link opens; a "denied" says why in its third word
    local ok,why,detail=sf.npc_possess(actor,npc,LINK_RANGE,LINK_DRAIN,LINK_FORCE)
    if not ok then
        if why=="unavailable" then tell(actor,"This server does not allow sharing a creature's mind.")
        elseif why=="denied" and LINK_WHY[detail] then tell(actor,LINK_WHY[detail])
        else tell(actor,"The creature's mind slips away from you. "..why_text(why)) end
        return
    end
    -- the trance takes the hand, the use key is refused while linked and the Force keys end the
    -- link, so a lit light could only drain unseen from the kneeling body: it goes out
    if light[actor] then light_off(actor,false) end
    sf.actor_cast(actor,"trance",TRANCE_MS)
    local l={npc=npc,renew=clock+LINK_RENEW,secs=LINK_FX_SECS}
    l.fx_npc=sf.fx_attach(npc,"aura=sense color="..LINK_COLOR.." pulse=30 secs="..LINK_FX_SECS) or nil
    l.fx_self=sf.fx_attach(actor,"at=head sprite=mote size=3 color="..LINK_COLOR.." pulse=40 secs="..LINK_FX_SECS) or nil
    link[actor]=l
    sf.chip(actor,CHIP_LINK,"Animal link","accent",0)
    sf.chip(actor,CHIP_FORCE,"Force {force}","plain",0)   -- live on the client, no further calls
end

local function link_drop(actor)
    local l=link[actor]
    link[actor]=nil
    if l then fx_clear(l.fx_npc);fx_clear(l.fx_self) end
    sf.chip(actor,CHIP_LINK)
    sf.chip(actor,CHIP_FORCE)
    sf.actor_cast(actor)   -- always explicit: a trance that simply times out snaps upright
    return l
end

-- npc: the host's target= (an NPC tagged animal, alive, in reach when the press was taken)
local function animal_use(actor,r,npc)
    local info=sf.actor_info(npc)
    if not info or not info.alive then tell(actor,"That creature is beyond your reach.");return end
    if r>=3 and (info.calm or not info.hostile) then possess(actor,npc);return end
    -- 0.5.6: a calm this plugin keeps until hurt cannot be bettered below rank 3, and sf.npc_calm
    -- with seconds would SHORTEN it (the host sets the new timer): one player's rank 1 press used
    -- to cut another's rank 2 calm to ten seconds, and a rank 2 press paid 15 Force for nothing
    local c=calm[npc]
    if info.calm and c and c.hurt then tell(actor,"That creature is already calm until something hurts it.");return end
    calm_it(actor,npc,r,r>=2,info.calm)
end

-- a renewal is a CHANGE of secs (an update with the same secs keeps the old expiry), so the two
-- lifetimes alternate: n, n+1, n, ...
local function renewed(secs,base) if secs==base then return base+1 end return base end

-- ---------------------------------------------------------------- events
local ENDED={
    hurt="Pain broke your link with the creature.",
    force="Your Force ran out and the link broke.",
    range="The creature went too far from your body and the link broke.",
    dead="The creature died and the link broke.",
}

return {
    ability_use=function(actor,detail)
        local id,lv,target=id_level(detail)
        if not lv or lv<1 then return end
        local r=rank3(lv)
        if id==ANIMAL then
            if target then animal_use(actor,r,target) end
        elseif id==LIGHT then
            -- on or off is the host's: a toggle that is ON is pressed off without need=
            local _,active=sf.ability_state(actor,LIGHT)
            if active then light_off(actor,false) else light_on(actor,r) end
        end
    end,

    -- force | death | logout | level | plugin: the host has already stopped it; every effect of
    -- the light (the hand, the ring or the explorers) is cleared. A new rank (bought, lowered or
    -- raised again on MORE POWERS, refunded, another character) ends the light "level": it stays
    -- out until the player presses it again, and then takes the new rank's orbs and drain. A late
    -- end of a light the player has lit again since (the host says it is on) is not ours to clear.
    ability_end=function(actor,detail)
        if sf.split(detail," ",2)[1]==LIGHT and light[actor] then
            local _,active=sf.ability_state(actor,LIGHT)
            if not active then light_off(actor,true) end
        end
    end,

    -- a purchase, a rank lowered (to 0 too) or raised again within what was bought, a refund, a
    -- login or a character switch; the level is the rank IN USE, which is also the rank the next
    -- ability_use carries. Any lit light has already ended "level" and is not lit again here.
    ability_level=function(actor,detail)
        local id,lv=id_level(detail)
        if id==ANIMAL and lv and lv<3 and link[actor] then
            sf.npc_release(actor)   -- possess_end follows and cleans up
        end
    end,

    -- "end <time|hurt|clear|gone|possess> <token>": only the end of the calm we hold the token of
    -- clears its aura; a late end of an earlier calm (refreshed or replaced since) is ignored.
    -- possess: a link (ours or anyone's) took the animal, which ends its calm as it begins.
    npc_calm=function(npc,detail)
        local c=calm[npc]
        local f=sf.split(detail," ",4)
        if c and c.token==uint(f[3],9999999) then calm_drop(npc) end
    end,

    -- release | hurt | force | range | dead | gone | other
    possess_end=function(actor,reason)
        local l=link_drop(actor)
        if ENDED[reason] then tell(actor,ENDED[reason]) end
        sf.ability_cooldown(actor,ANIMAL,LINK_COOLDOWN)
        -- a creature let go near the caster's kneeling body stays calm a moment longer
        if l and reason~="dead" and reason~="gone" then
            local ok,token=sf.npc_calm(l.npc,CALM_SECS)
            if ok then calm_keep(l.npc,token,false,false,CALM_SECS) end
        end
    end,

    -- once a second, housekeeping only (the Force chip draws itself):
    --   * links, SWEEP a tick in turn: a caster whose handle went stale without a possess_end has
    --     its link effects cleared; a live link's effects are renewed every LINK_RENEW ticks;
    --   * calms, CALM_SWEEP a tick in turn: one that is over (or whose animal is gone) is
    --     forgotten and its aura cleared; an until-hurt one's aura is renewed while a player is
    --     near enough to see it, and comes back if it lapsed and someone is near again.
    -- At most 60 host calls and the event's 8 effect attach / update calls.
    tick=function()
        local fxLeft=8
        clock=clock+1
        local keys={}
        for actor in pairs(link) do keys[#keys+1]=actor end
        local n=#keys
        if n>0 then
            for k=1,math.min(n,SWEEP) do
                local actor=keys[(turn+k-1)%n+1]
                local l=link[actor]
                if not sf.actor_info(actor) then
                    link[actor]=nil                 -- nothing will name this handle again
                    fx_clear(l.fx_npc);fx_clear(l.fx_self)
                elseif clock>=l.renew and fxLeft>=2 then
                    fxLeft=fxLeft-2
                    l.secs=renewed(l.secs,LINK_FX_SECS)
                    l.renew=clock+LINK_RENEW
                    if l.fx_npc and not sf.fx_update(l.fx_npc,"secs="..l.secs) then l.fx_npc=nil end
                    if l.fx_self and not sf.fx_update(l.fx_self,"secs="..l.secs) then l.fx_self=nil end
                end
            end
            turn=(turn+SWEEP)%n
        end
        keys={}
        for npc in pairs(calm) do keys[#keys+1]=npc end
        n=#keys
        if n==0 then return end
        for k=1,math.min(n,CALM_SWEEP) do
            local npc=keys[(cturn+k-1)%n+1]
            local c=calm[npc]
            local info=sf.actor_info(npc)
            if not info or not info.alive or not info.calm then
                calm_drop(npc)                      -- its end event may still come: it finds nothing
            elseif c.hurt then
                local near=sf.actors_near(npc,AURA_SEEN,"player")
                if near and #near>0 then
                    if c.fx and fxLeft>=1 then
                        fxLeft=fxLeft-1
                        c.secs=renewed(c.secs,AURA_SECS)
                        if not sf.fx_update(c.fx,"secs="..c.secs) then c.fx=false end
                    end
                    if not c.fx and fxLeft>=1 then
                        fxLeft=fxLeft-1
                        c.secs=AURA_SECS
                        c.fx=sf.fx_attach(npc,calm_spec(c.motes,AURA_SECS)) or false
                    end
                end
            end
        end
        cturn=(cturn+CALM_SWEEP)%n
    end,

    -- the until-hurt calms this plugin began would otherwise outlast it for good (the host keeps
    -- a calm as NPC state): end them, so the animals take up their fight again. Timed ones run out
    -- by themselves. The host does not rate (or count) sf.npc_calm_end during `shutdown`.
    shutdown=function()
        local ended=0
        for npc,c in pairs(calm) do
            if c.hurt and ended<SHUTDOWN_ENDS then ended=ended+1;sf.npc_calm_end(npc) end
        end
        calm={};link={};light={}
    end,
}
