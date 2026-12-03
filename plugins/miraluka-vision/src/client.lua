-- Miraluka Vision client: the switch, the settings panel, and the whole LOOK of Force sight,
-- built from the game's generic view effects (capability view.effects, sf.view). The game knows
-- nothing about Miraluka: every number below that shapes the look, and every shader (this
-- package's shaders/plugin_miraluka_vision.shader), is this plugin's.
--
--   plugin open miraluka_vision   (bind it to a key)
--     vision off -> turn it on with the saved settings and say so (no panel)
--     vision on  -> show the settings scene
--
-- sf.view refuses (fails the plugin on) an unknown key or an out-of-range value, so the table
-- is only ever built by view_table() from clamped integers. Scene
-- documents (codemp/game/sfp_scene.h) are valid by construction: every text is this file's
-- own, every number an integer laid out inside the panel. Coordinates are TENTHS of a virtual
-- 640x480 unit, panel-local; content from 48, status at h-46, footer at h-32.
--
-- The panel has two pages behind a tab row: WORLD (looks, Strength, Lines, World, Detail,
-- Pulse, Mist) and LIVING (Aura, Through walls, Wisps, Ripple, Colour, Stillness). The page
-- is remembered for as long as this VM lives; it is not part of the saved settings.

local W,H,PX,CW=2800,3400,170,2460
local CX,CWID=1300,1330                       -- the control column of every row
local ROW0,ROWH=480,300

-- Through-walls reach, world units (index 1 = line of sight only).
local RANGES={0,128,256,384,512}
local RANGE_NAMES={"Off","Near","Room","Far","Farthest"}
-- Aura colours: name, r, g, b.
local COLOURS={
    {"Pale blue",170,200,255},
    {"Violet",185,150,255},
    {"Gold",255,205,115},
    {"Sea green",110,225,190},
    {"Ember red",255,120,90},
    {"White",245,245,245},
}
-- One-click looks: they set lines, world and detail and nothing else. Veil leaves detail
-- alone (with no lines it does nothing) and so matches whatever detail is.
local LOOKS={
    {id="look_veil",  name="VEIL",  lines=0, world=100},
    {id="look_traced",name="TRACED",lines=60,world=50, detail=50},
    {id="look_echo",  name="ECHO",  lines=90,world=0,  detail=40},
}
local DEFAULTS={veil=70,aura=80,range=4,still=30,mist=50,wisps=1,ripple=0,colour=1,
                lines=60,world=50,detail=50,pulse=1}
local S={}                                    -- the current settings (range and colour are indexes)
local function reset() for k,v in pairs(DEFAULTS) do S[k]=v end end
reset()

-- Saved as a table under this map's key "draft" (sf.data scope "map"), reach in world units:
--   {veil=, aura=, reach=, still=, mist=, wisps=, ripple=, colour=, lines=, world=, detail=, pulse=}
-- 0.2.0 kept the line "MV2 veil aura reach still mist wisps ripple colour lines world detail
-- pulse" (MV1, 0.1.0: the first eight alone, the four new ones at their defaults); the game moved
-- it here as that string, which still loads and is replaced by the table at the next change.
local KEY="draft"
local FIELDS={"veil","aura","reach","still","mist","wisps","ripple","colour","lines","world","detail","pulse"}
local loaded=false
local saved=nil                               -- the settings last read or written, as one line
local keep=false                              -- the read failed: never write over what is there
local on=false                                -- is the vision up (as the host last answered)
local up=false                                -- is our scene shown
local page="world"                            -- the page shown: "world" or "living"

-- ---------------------------------------------------------------- settings storage
local function record()
    return {veil=S.veil,aura=S.aura,reach=RANGES[S.range],still=S.still,mist=S.mist,wisps=S.wisps,ripple=S.ripple,
            colour=S.colour,lines=S.lines,world=S.world,detail=S.detail,pulse=S.pulse}
end
local function sig(t) local o={} for i,k in ipairs(FIELDS) do o[i]=t[k] end return table.concat(o," ") end
-- a whole number 0..max, from the table's number or the old line's text (a float is refused)
local function num(v,max)
    if type(v)=="number" then v=tostring(v) end
    return C.uint(v,max)
end
local function step10(v)
    local n=num(v,100)
    if n and n%10==0 then return n end
    return nil
end
-- settings from the stored fields, every one in range, or nil
local function settings(f)
    local t={veil=step10(f.veil),aura=step10(f.aura),still=step10(f.still),mist=step10(f.mist),
             wisps=num(f.wisps,1),ripple=num(f.ripple,1),colour=num(f.colour,#COLOURS),
             lines=step10(f.lines),world=step10(f.world),detail=step10(f.detail),pulse=num(f.pulse,1)}
    local reach=num(f.reach,512)
    for i=1,#RANGES do if RANGES[i]==reach then t.range=i end end
    for _,k in ipairs({"veil","aura","range","still","mist","wisps","ripple","colour","lines","world","detail","pulse"}) do
        if t[k]==nil then return nil end
    end
    if t.colour<1 then return nil end
    return t
end
local function decode(v)
    if type(v)=="table" then
        local d={}
        for _,k in ipairs(FIELDS) do
            if type(v[k])~="number" then return nil end
            d[k]=v[k]
        end
        return settings(d)
    end
    if type(v)~="string" or #v>64 then return nil end
    local f=C.split(v," ")
    local v2=#f==13 and f[1]=="MV2"
    if not v2 and not (#f==9 and f[1]=="MV1") then return nil end
    local d={veil=f[2],aura=f[3],reach=f[4],still=f[5],mist=f[6],wisps=f[7],ripple=f[8],colour=f[9],
             lines=DEFAULTS.lines,world=DEFAULTS.world,detail=DEFAULTS.detail,pulse=DEFAULTS.pulse}
    if v2 then d.lines,d.world,d.detail,d.pulse=f[10],f[11],f[12],f[13] end
    return settings(d)
end
-- "none": the defaults. "corrupt": the defaults, written over at the next change. Anything else
-- (the disk failed): the defaults for this session, the stored settings left as they are.
local function load()
    if loaded then return end
    loaded=true
    local v,why=sf.data.get("map",KEY)
    if v==nil and why~="none" and why~="corrupt" then keep=true end
    local t=decode(v)
    if t then for k,x in pairs(t) do S[k]=x end;saved=sig(record()) end
end
local function save()
    if keep then return end
    local t=record()
    local l=sig(t)
    if l~=saved and sf.data.put("map",KEY,t) then saved=l end
end

-- ---------------------------------------------------------------- the look
-- Every number that makes the picture Miraluka. Levels are percent unless noted.
local ART="models/plugins/miraluka_vision/"
local LOOK={
    ease_in=1000,ease_out=700,
    stagger=25,                               -- the world drains over the first 75% of the ease,
                                              -- the auras bloom over the last 75%
    -- the veil at Strength 100: dim and cold but never black (-0.55 stop, the darks lifted)
    grade={exposure=-55,saturation=22,contrast=92,shadows=14,highlights=-12,warmth=-32,tint=-3,
           sharpness=-18,breathe=6},
    fill=45,rim=100,rim_grow=3,far=43,        -- the three shells; far is the through-wall ghost
    move=35,flare=80,pulse=10,wave=45,        -- brighter while moving / channelling, the slow
                                              -- pulse, and as the ripple ring passes
    motes={every=1300,life=2800,rise=14,size=19,level=55,range=1000},
    mist={r=191,g=217,b=255,level=225,breathe=30},   -- level (1/10000) at Mist 100: ~2% haze
    frame={r=3,g=4,b=8,level=55,breathe=10},  -- level x Strength: the dark frame, alpha 0.55 at 100
    ripple={every=9000,first=3500},           -- the ring alone
    pulse_wave={every=6000,first=1500},       -- with the traced lines' pulse (the pulse's cadence wins)
    speed=450,reach=1400,width=260,           -- the wave front, units
    ring={radius=700,time=2200,level=30},     -- the ground ring
    line_whiten=15,shimmer=12,keep=100,       -- line colour moved 15% to white; the auras and
                                              -- anything bright keep their light under the dimming
    mist_floor=35,                            -- with the lines drawn, the mist x (35 + 65 x World)%
}
local function view_table()
    local c=COLOURS[C.clamp(S.colour,1,#COLOURS)]
    local r,g,b=c[2],c[3],c[4]
    local veil=C.clamp(S.veil,0,100)
    local reach=RANGES[C.clamp(S.range,1,#RANGES)]
    local lines,world=C.clamp(S.lines,0,100),C.clamp(S.world,0,100)
    local edges=sf.view_supports("edges") and (lines>0 or world<100)
    local pulse=edges and S.pulse==1 and lines>0
    local ripple=S.ripple==1
    local t={motion=100-C.clamp(S.still,0,100),ease_in=LOOK.ease_in,ease_out=LOOK.ease_out,stagger=LOOK.stagger}
    local G=LOOK.grade
    t.grade={strength=veil,exposure=G.exposure,saturation=G.saturation,contrast=G.contrast,shadows=G.shadows,
             highlights=G.highlights,warmth=G.warmth,tint=G.tint,sharpness=G.sharpness,breathe=G.breathe}
    local shells={{shader=ART.."aura_fill",level=LOOK.fill},{shader=ART.."aura_rim",level=LOOK.rim,grow=LOOK.rim_grow}}
    if reach>0 then shells[3]={shader=ART.."aura_far",level=LOOK.far,through=reach} end
    t.beings={r=r,g=g,b=b,strength=C.clamp(S.aura,0,100),move=LOOK.move,flare=LOOK.flare,pulse=LOOK.pulse,
              wave=LOOK.wave,shells=shells}
    if S.wisps==1 then
        local M=LOOK.motes
        t.motes={shader=ART.."mote",every=M.every,life=M.life,rise=M.rise,size=M.size,level=M.level,range=M.range}
    end
    -- the haze, kept near black when the lines are drawn over a dimmed world; then the frame
    local mist=C.clamp(S.mist,0,100)*LOOK.mist.level             -- percent x level
    if edges and lines>0 then mist=mist*(LOOK.mist_floor*100+(100-LOOK.mist_floor)*world)//1000000
    else mist=mist//100 end
    t.overlays={
        {shader=ART.."mist",r=LOOK.mist.r,g=LOOK.mist.g,b=LOOK.mist.b,a=255,level=mist,breathe=LOOK.mist.breathe},
        {shader=ART.."frame",r=LOOK.frame.r,g=LOOK.frame.g,b=LOOK.frame.b,a=255,level=LOOK.frame.level*veil,breathe=LOOK.frame.breathe},
    }
    if ripple or pulse then
        local W=pulse and LOOK.pulse_wave or LOOK.ripple
        t.wave={every=W.every,first=W.first,speed=LOOK.speed,reach=LOOK.reach,width=LOOK.width}
        if ripple then
            -- half the aura colour, half cool white
            t.wave.ring={shader=ART.."ring",r=(r+200)//2,g=(g+220)//2,b=(b+255)//2,level=LOOK.ring.level,
                         radius=LOOK.ring.radius,time=LOOK.ring.time}
        end
    end
    if edges then
        local w=LOOK.line_whiten
        t.edges={level=lines,r=r+(255-r)*w//100,g=g+(255-g)*w//100,b=b+(255-b)*w//100,world=world,
                 detail=C.clamp(S.detail,0,100),keep=LOOK.keep,shimmer=LOOK.shimmer,pulse=pulse}
    end
    return t
end
local why=nil                                 -- the host's last refusal, for the status line
local function apply()
    local ok,reason=sf.view(view_table())
    on=ok==true;why=reason
end

local function look_matches(L)
    return S.lines==L.lines and S.world==L.world and (L.detail==nil or S.detail==L.detail)
end

-- ---------------------------------------------------------------- document building
local D,EN={},{}
local function add(s) D[#D+1]=s end
local function label(i,s)
    add("txt||"..PX.."|"..(ROW0+i*ROWH+50).."|"..(CX-PX-60).."|l|2|62|text|"..s)
end
local function line(x,y,w,h) add("line|"..x.."|"..y.."|"..w.."|"..h) end
local function st(sc,tone,s) add("seg|t|2|"..sc.."|"..tone.."|"..s) end
local function sg(w) add("seg|g|"..w) end
local function clear() add("seg|f|00000000") end
local function sb(act,style,enabled,s)
    if enabled then EN[act]=true end
    add("seg|b|"..act.."|"..style.."|"..(enabled and "1" or "0").."|"..s)
end
local function stepper(i,name,key,value,lo,hi,shown)
    label(i,name)
    line(CX,ROW0+i*ROWH,CWID,240)
    sb(key.."_dn","m",value>lo,"-");clear();st(62,"text",shown);clear();sb(key.."_up","m",value<hi,"+")
end
local function toggle(i,name,key,value)
    label(i,name)
    line(CX,ROW0+i*ROWH,CWID,240)
    sb(key.."_on",value==1 and "p" or "m",true,"ON");clear();sb(key.."_off",value==0 and "p" or "m",true,"OFF")
end
local function tabs()
    -- row 0 across the whole content width: the two page tabs, a hairline after them
    line(PX,ROW0,CW,240)
    sb("page_world",page=="world" and "p" or "m",true,"WORLD");sg(60)
    sb("page_living",page=="living" and "p" or "m",true,"LIVING");clear()
end
local function looks(i)
    -- the three buttons are too wide for the control column, so this row spans the content
    -- width: its label as a text segment, the buttons ending on the control column's edge
    line(PX,ROW0+i*ROWH,CW,240)
    st(62,"text","Look");clear()
    for n,L in ipairs(LOOKS) do
        if n>1 then sg(60) end
        sb(L.id,look_matches(L) and "p" or "m",true,L.name)
    end
end

local function render()
    if not up then return end
    D={"SCN1","panel|"..W.."|"..H.."|r","title|MIRALUKA VISION","sub|Force sight: the room traced in light, the living aglow."};EN={}
    tabs()
    if page=="world" then
        looks(1)
        stepper(2,"Strength","veil",S.veil,0,100,S.veil.."%")
        stepper(3,"Lines","lines",S.lines,0,100,S.lines.."%")
        stepper(4,"World","world",S.world,0,100,S.world.."%")
        stepper(5,"Detail","detail",S.detail,0,100,S.detail.."%")
        toggle(6,"Pulse","pulse",S.pulse)
        stepper(7,"Mist","mist",S.mist,0,100,S.mist.."%")
    else
        stepper(1,"Aura","aura",S.aura,0,100,S.aura.."%")
        stepper(2,"Through walls","range",S.range,1,#RANGES,RANGE_NAMES[S.range])
        toggle(3,"Wisps","wisps",S.wisps)
        toggle(4,"Ripple","ripple",S.ripple)
        local c=COLOURS[S.colour]
        label(5,"Colour")
        line(CX,ROW0+5*ROWH,CWID,240)
        add("seg|s|white|160|160|"..C.hex2(c[2])..C.hex2(c[3])..C.hex2(c[4]))
        sg(60);st(62,"text",c[1]);clear();sb("colour_next","m",true,"NEXT")
        stepper(6,"Stillness","still",S.still,0,100,S.still.."%")
    end
    if on then add("status|muted|Force sight is on. Changes apply at once.")
    elseif why=="busy" then add("status|bad|Another plugin is changing your view. Turn it off first.")
    else add("status|bad|Vision refused here, or it could not start.") end
    line(100,H-320,2600,240)
    sb("turn_off","m",true,"TURN OFF");sg(60);sb("defaults","m",true,"DEFAULTS");clear();sb("host_close","m",true,"CLOSE")
    local doc=D[1]
    for i=2,#D do doc=doc.."\n"..D[i] end
    sf.scene(doc)
end

-- ---------------------------------------------------------------- actions
local STEP={veil={10,0,100},aura={10,0,100},range={1,1,#RANGES},still={10,0,100},mist={10,0,100},
            lines={10,0,100},world={10,0,100},detail={10,0,100}}
local TOGGLES={wisps=true,ripple=true,pulse=true}
local function change(id)
    if id=="defaults" then reset();return true end
    if id=="colour_next" then S.colour=S.colour%#COLOURS+1;return true end
    for _,L in ipairs(LOOKS) do
        if id==L.id then
            S.lines=L.lines;S.world=L.world
            if L.detail then S.detail=L.detail end
            return true
        end
    end
    local n=#id
    if n>3 and string.sub(id,n-2)=="_on" and TOGGLES[string.sub(id,1,n-3)] then S[string.sub(id,1,n-3)]=1;return true end
    if n>4 and string.sub(id,n-3)=="_off" and TOGGLES[string.sub(id,1,n-4)] then S[string.sub(id,1,n-4)]=0;return true end
    if n>3 then
        local key,dir=string.sub(id,1,n-3),string.sub(id,n-2)
        local s=STEP[key]
        if s and (dir=="_up" or dir=="_dn") then
            S[key]=C.clamp(S[key]+(dir=="_up" and s[1] or -s[1]),s[2],s[3])
            return true
        end
    end
    return false
end

return {
    open=function()
        load()
        on=sf.view_state()=="on"              -- the game may have dropped it since we last asked
        if not on then
            apply()
            if on then sf.notice("Miraluka vision on. Press again for settings.")
            elseif why=="busy" then sf.notice("Another plugin is changing your view. Turn it off first.")
            else sf.notice("Miraluka vision is not allowed on this server, or it could not start.") end
            return
        end
        up=true;render()
    end,
    close=function() up=false end,
    action=function(id)
        if type(id)~="string" or not EN[id] then return end
        load()
        if id=="turn_off" then
            sf.view();on=false
            up=false;EN={}
            sf.scene()
            return
        end
        if id=="page_world" then page="world"
        elseif id=="page_living" then page="living"
        elseif change(id) then apply();save() end
        render()
    end,
}
