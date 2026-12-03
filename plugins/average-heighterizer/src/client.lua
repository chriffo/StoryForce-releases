-- Average Heighterizer: the client half. It OWNS the director's settings: they are saved on this
-- PC in the data store's profile scope, key "settings", which is the readable file
--     <homepath>/StoryForce/plugin-data/average_heighterizer/profile/settings.json
-- (copy it to share a set of heights). The server keeps nothing: when it says hello (on connect)
-- and after every change, this half sends the settings over (`sync`) and the server holds them in
-- memory while the director is connected, rolls with them and offers the AHZ stop on their Scale
-- dial. A change is WRITTEN AT ONCE (the host gives a plugin no event as the game unloads it, so a
-- write left for later could be lost to a map change; the store allows 40 writes a second) and
-- SENT a moment later (the "flush" timer), so a run of clicks costs one message, not one each. A
-- send lost to an unload costs nothing: the next hello asks for the settings again.
-- A hello only sends: the file is written only after the player changes something (here, or
-- /ahz on | off), never over a file whose `v` is newer than this version writes or one that
-- could not be read for any reason but `corrupt`; a corrupt file is replaced by the first change,
-- and the window's status line says so until then. Model rows past the 24 the server takes are
-- kept and written back, unused.
--
-- The window is one ui.scene popup in the menu style with ui.widgets (a switch, sliders, a list),
-- opened from Settings > PLUGINS. Coordinates are TENTHS of a virtual 640x480 unit, panel-local. A
-- document must be valid or the plugin fails, so every piece of text from the server is checked
-- or passed through sf.clean. Only open and action may open the window; anything else only
-- refreshes it (`up`).
--
-- ADVANCED is per MODEL: ADD MODEL opens the game's player model picker (sf.model_pick: Find,
-- favourites, a turning preview), and the picked model's folder ("chewbacca" for any of its
-- skins) gets its own row, starting from the general values. Sliders stop at the connected
-- server's range (the scales it lets a player give themselves); a saved value outside it is kept
-- as it is (another server may allow it) and the server clamps the height it gives. Such a slider
-- reaches out to the saved value, and any value along it is taken (span()), so it never snaps
-- back.

local MAGIC="AHZ1"
local KEY="settings"
local FILE="plugin-data/average_heighterizer/profile/settings.json"
local FLUSH_MS=250
local PH_SIMPLE,PH_ADV=3370,3870
local PW_SIMPLE,PW_ADV=3400,6000
local PX,CW=170,3060                 -- the left column: the switch, the mode, the general heights
local RX,RW=3400,2430                -- the right column (advanced): models
local RH=190                         -- list row height
local ROWS=5                         -- list rows shown
local WELL,BACKING="0A0D1480","0B0F1A70"
local SCALE_LO,SCALE_HI=25,400
local SPREAD_MAX=40
local MODELS_MAX=24                  -- model rows used and synced
local EXTRA_MAX=200                  -- further rows a file may hold, kept and written back unused
local FORMAT=4                       -- the file's `v`
local LIST_MAX=32                    -- rows the list shows (saved ones, then placed ones)

-- ---------------------------------------------------------------- state
local up=false
local st=nil                         -- the settings (load()): {on, mode "s"|"a", mean, spread, min, max, models={{m,mean,spread,min,max}}}
local srv={known=false,lo=SCALE_LO,hi=SCALE_HI,dir=false,placed={}}   -- what the server last said
local owe_write=false                -- the player changed st since the last write
local owe_sync=false                 -- the server has not been sent st since it asked or it changed
local armed=false                    -- the flush timer is running
local sel=nil                        -- the selected model's folder
local status=nil                     -- {tone=, text=}
local REV,SIG=1,""
local EN={}                          -- action ids live in the last document
local rows={}                        -- the list as drawn: {m=, saved=}

-- ---------------------------------------------------------------- text
local function clean(s,max)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,max or 96)
    if t=="" then return nil end
    return t
end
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
-- a model folder: [a-z0-9_.-]{1,63}, not starting with a dot, no ".." (SFP_ValidNpcModel's rule
-- for one segment, so every name this half holds may be handed to sf.model_pick)
local function model_ok(s)
    if type(s)~="string" or #s<1 or #s>63 or string.byte(s,1)==46 then return false end
    for i=1,#s do
        local b=string.byte(s,i)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57) or b==95 or b==45 or b==46) then return false end
        if b==46 and string.byte(s,i+1)==46 then return false end
    end
    return true
end
-- "chewbacca/default" -> "chewbacca"; nil when it is no model folder
local function model_key(s)
    if type(s)~="string" then return nil end
    for i=1,#s do
        if string.byte(s,i)==47 then s=string.sub(s,1,i-1);break end
    end
    s=string.lower(s)
    if model_ok(s) then return s end
    return nil
end
-- an integer in lo..hi from a stored number, else def
local function num(v,lo,hi,def)
    if type(v)~="number" or v~=v then return def end
    v=math.floor(v+0.5)
    if v<lo or v>hi then return def end
    return v
end

-- ---------------------------------------------------------------- the saved settings
local function defaults() return {on=false,mode="s",mean=100,spread=5,min=85,max=115,models={},extra={}} end
local function row_of(m)
    for i,r in ipairs(st.models) do if r.m==m then return r,i end end
    return nil
end
-- whatever the file held, as a valid table (a hand-edited or shared file keeps every field it
-- can and defaults the rest). A model row without its own shortest / tallest reads as its
-- average -+ three spreads. Rows past MODELS_MAX go to s.extra, while the whole write stays well
-- under the store's 16384 bytes (ROW_JSON bounds one row's JSON, numbers at 8 bytes).
local ROW_JSON,ROWS_JSON=73,15000
local function norm(t)
    local s=defaults()
    if type(t)~="table" then return s end
    s.on=t.on==true
    s.mode=t.mode=="advanced" and "a" or "s"
    s.mean=num(t.mean,SCALE_LO,SCALE_HI,100)
    s.spread=num(t.spread,0,SPREAD_MAX,5)
    s.min=num(t.min,SCALE_LO,SCALE_HI,85)
    s.max=num(t.max,SCALE_LO,SCALE_HI,115)
    if s.min>s.max then s.min,s.max=s.max,s.min end
    if type(t.models)=="table" then
        local have,bytes={},0
        for _,r in ipairs(t.models) do
            if #s.extra>=EXTRA_MAX then break end
            local m=type(r)=="table" and model_key(r.m) or nil
            if m and not have[m] then
                bytes=bytes+#m+ROW_JSON
                if bytes>ROWS_JSON then break end
                have[m]=true
                local mean=num(r.mean,SCALE_LO,SCALE_HI,s.mean)
                local spread=num(r.spread,0,SPREAD_MAX,s.spread)
                local a=num(r.min,SCALE_LO,SCALE_HI,math.max(SCALE_LO,mean-3*spread))
                local b=num(r.max,SCALE_LO,SCALE_HI,math.min(SCALE_HI,mean+3*spread))
                if a>b then a,b=b,a end
                local list=#s.models<MODELS_MAX and s.models or s.extra
                list[#list+1]={m=m,mean=mean,spread=spread,min=a,max=b}
            end
        end
    end
    return s
end
-- the file as read: nil (absent or read), "corrupt" (replaced by the first change), "newer" (a
-- later version's: never written over) or "unread" (any other refusal: never written over)
local file=nil
local FILE_NOTE={
    corrupt="Your saved settings could not be read: they are replaced only when you change a setting.",
    newer="Your settings file is from a newer version of this plugin: changes last until you leave.",
    unread="Your saved settings could not be read: changes last until you leave.",
}
local function load()
    if st then return st end
    local v,why=sf.data.get("profile",KEY)
    st=norm(v)
    if v==nil then
        file=(why=="corrupt" and "corrupt") or (why~="none" and "unread") or nil
    elseif type(v)=="table" and type(v.v)=="number" and v.v>FORMAT then
        file="newer"
    end
    return st
end
local function stored()
    local models={}
    for _,r in ipairs(st.models) do models[#models+1]={m=r.m,mean=r.mean,spread=r.spread,min=r.min,max=r.max} end
    for _,r in ipairs(st.extra) do models[#models+1]={m=r.m,mean=r.mean,spread=r.spread,min=r.min,max=r.max} end
    return {v=FORMAT,on=st.on,mode=st.mode=="a" and "advanced" or "simple",mean=st.mean,spread=st.spread,min=st.min,max=st.max,models=models}
end

-- ---------------------------------------------------------------- to the server
local function sync_message()
    local f={MAGIC,"sync",(st.on and "1" or "0").." "..st.mode.." "..st.mean.." "..st.spread.." "..st.min.." "..st.max}
    for _,r in ipairs(st.models) do f[#f+1]=r.m.." "..r.mean.." "..r.spread.." "..r.min.." "..r.max end
    return table.concat(f,"\n")
end
-- write what is owed to the file; false when the store's rate refused it (try again later)
local function write()
    if not owe_write then return true end
    if file=="newer" or file=="unread" then
        owe_write=false          -- kept in memory only (the window's status line says so)
        return true
    end
    local ok,why=sf.data.put("profile",KEY,stored())
    if not ok and why=="rate" then return false end
    if ok then
        file=nil
    else
        status={tone="bad",text="Your settings could not be saved on this PC ("..(clean(why,20) or "error")..")."}
    end
    owe_write=false
    return true
end
-- write what is owed to the file and send what is owed to the server; true when both are done
local function flush()
    if not write() then return false end
    if owe_sync then
        local sent,w=sf.send(sync_message())
        if not sent and (w=="rate" or w=="full") then return false end
        owe_sync=false
    end
    return true
end
local function arm(ms)
    if not armed and sf.timer("flush",ms or FLUSH_MS) then armed=true end
end
-- a change: kept and written at once, sent a moment later
local function changed() owe_write=true;owe_sync=true;write();arm() end

-- ---------------------------------------------------------------- document
local D={}
local function add(s) D[#D+1]=s end
local function tx(x,y,w,align,font,sc,tone,s)
    local t=clean(s,96)
    if t then add("txt||"..x.."|"..y.."|"..w.."|"..align.."|"..font.."|"..sc.."|"..tone.."|"..t) end
end
local function box(x,y,w,h,tone) add("spr||"..x.."|"..y.."|"..w.."|"..h.."|white|"..tone.."||") end
local function line(y,h,x,w) add("line|"..x.."|"..y.."|"..w.."|"..h) end
local function st_(tone,s,sc,font) local t=clean(s,96);if t then add("seg|t|"..(font or 2).."|"..(sc or 55).."|"..tone.."|"..t) end end
local function sg(w) add("seg|g|"..w) end
local function sfill(tone) add("seg|f|"..(tone or "00000000")) end
local function sb(act,label,primary,on)
    if on then EN[act]=true end
    add("seg|b|"..act.."|"..(primary and "p" or "m").."|"..(on and "1" or "0").."|"..label)
end
local function so(act,value,on)
    if on then EN[act]=true end
    add("seg|o|"..act.."|"..(value and "1" or "0").."|"..(on and "1" or "0").."|")
end
-- a slider's ends: lo..hi reaching out to its value (a saved value outside the server's range);
-- the action takes any value along it
local function span(value,lo,hi) return math.min(lo,value),math.max(hi,value) end
-- a labelled slider row at y: label in lw, the slider sw wide, then its value
local function slider(act,label,value,lo,hi,x,w,lw,sw,y,on)
    lo,hi=span(value,lo,hi)
    if hi<=lo then hi=lo+1 end
    tx(x,y+45,lw,"l",2,50,"text",label)
    line(y,200,x+lw,w-lw)
    if on then EN[act]=true end
    add("seg|r|"..act.."|"..value.."|"..lo.."|"..hi.."|1|"..(on and "1" or "0").."|"..sw)
    sg(90);st_("text",""..value,52);sfill()
end
local function label(x,y,w,s) tx(x,y,w,"l",1,52,"accent",s) end

local function left(en)
    local adv=st.mode=="a"
    local y=480
    line(y,220,PX,CW);so("on",st.on,en);sg(80);st_("text","AHZ on my NPC Scale dial",58);sfill()
    y=y+270
    line(y,220,PX,CW);st_("muted","Mode",50);sg(140)
    sb("mode_s","SIMPLE",not adv,en);sg(120);sb("mode_a","ADVANCED",adv,en);sfill()
    y=y+270
    line(y,60,PX,CW);sfill("muted");y=y+110
    label(PX,y,CW,adv and "MODELS WITHOUT THEIR OWN HEIGHT" or "EVERY NPC YOU PLACE AT AHZ");y=y+170
    slider("mean","Average",st.mean,srv.lo,srv.hi,PX,CW,800,1700,y,en);y=y+240
    slider("spread","Spread",st.spread,0,20,PX,CW,800,1700,y,en);y=y+240
    slider("min","Shortest",st.min,srv.lo,srv.hi,PX,CW,800,1700,y,en);y=y+240
    slider("max","Tallest",st.max,srv.lo,srv.hi,PX,CW,800,1700,y,en);y=y+260
    local a,b=math.max(st.min,st.mean-st.spread),math.min(st.max,st.mean+st.spread)
    if a>b then a,b=b,a end
    tx(PX,y,CW,"l",2,44,"muted","About two in three land between "..a.." and "..b..", none below "..st.min.." or above "..st.max..".")
    y=y+120
    if srv.known then
        tx(PX,y,CW,"l",2,44,"muted","This server allows "..srv.lo.."% to "..srv.hi.."%: no height goes outside that.")
    end
    y=y+130
    tx(PX,y,CW,"l",2,44,"muted","Placing an NPC, the Scale dial starts at AHZ. Wheel past it to")
    y=y+120
    tx(PX,y,CW,"l",2,44,"muted","choose a scale yourself. Scenes, triggers and props never change.")
    y=y+130
    tx(PX,y,CW,"l",2,40,"muted","Saved on this PC: "..FILE)
end

-- the list: saved models first, then models placed on this map that have none
local function list_rows()
    local out,have={}, {}
    for _,r in ipairs(st.models) do out[#out+1]={m=r.m,saved=true};have[r.m]=true end
    for _,m in ipairs(srv.placed) do
        if #out>=LIST_MAX then break end
        if not have[m] then have[m]=true;out[#out+1]={m=m,saved=false} end
    end
    for i=2,#out do
        local x,j=out[i],i-1
        while j>=1 and out[j].m>x.m do out[j+1]=out[j];j=j-1 end
        out[j+1]=x
    end
    return out
end
-- the row shown for m: its own, or the general values
local function shown(m)
    local r=row_of(m)
    if r then return r,true end
    return {m=m,mean=st.mean,spread=st.spread,min=st.min,max=st.max},false
end

local function right(en)
    local y=480
    line(y,220,RX,RW);st_("accent","MODELS",52,1);sfill();sb("pick","ADD MODEL",true,en)
    y=y+270
    rows=list_rows()
    if #rows==0 then
        tx(RX,y+40,RW,"l",2,46,"muted","No models yet.")
        tx(RX,y+180,RW,"l",2,44,"muted","ADD MODEL to find one, such as chewbacca.")
        tx(RX,y+300,RW,"l",2,44,"muted","Models placed on this map are listed here too.")
        return
    end
    local names={}
    for i,r in ipairs(rows) do names[i]=r.m end
    local sig=table.concat(names,",")
    if sig~=SIG then SIG=sig;REV=REV+1 end
    local seln=0
    for i,r in ipairs(rows) do if r.m==sel then seln=i end end
    local h=ROWS*RH
    box(RX-40,y-30,RW+80,h+60,WELL)
    add("list|l_models|"..RX.."|"..y.."|"..RW.."|"..h.."|"..RH.."|"..seln.."|"..seln.."|"..REV)
    EN.l_models=true
    for _,x in ipairs(rows) do
        local r,own=shown(x.m)
        add("row|"..(own and "text" or "muted").."|"..x.m.."|"..(own and (r.mean.." +-"..r.spread..", "..r.min.." to "..r.max) or "general").."||||")
    end
    y=y+h+90
    if seln==0 then
        tx(RX,y+40,RW,"l",2,44,"muted","Click a model to give it its own height.")
        return
    end
    local r,own=shown(sel)
    line(y,220,RX,RW);st_("text",r.m,58);sfill();sb("unmodel","USE GENERAL",false,en and own)
    y=y+260
    slider("tmean","Average",r.mean,srv.lo,srv.hi,RX,RW,650,1200,y,en);y=y+240
    slider("tspread","Spread",r.spread,0,20,RX,RW,650,1200,y,en);y=y+240
    slider("tmin","Shortest",r.min,srv.lo,srv.hi,RX,RW,650,1200,y,en);y=y+240
    slider("tmax","Tallest",r.max,srv.lo,srv.hi,RX,RW,650,1200,y,en)
end

local function render()
    if not up then return end
    load()
    local adv=st.mode=="a"
    local pw,ph=adv and PW_ADV or PW_SIMPLE,adv and PH_ADV or PH_SIMPLE
    local en=srv.known and srv.dir
    D,EN={"SCN1","panel|"..pw.."|"..ph.."|c","title|AVERAGE HEIGHTERIZER","sub|Random heights for the NPCs you place"},{}
    box(90,440,pw-180,ph-530,BACKING)
    left(en)
    if adv then right(en) end
    local s=status
    if not s and srv.known and not srv.dir then s={tone="bad",text="Only directors with the NPC tools can use this."} end
    if not s and file then s={tone="bad",text=FILE_NOTE[file]} end
    if not s and not srv.known then s={tone="muted",text="Asking the server..."} end
    local t=s and clean(s.text,90)
    if t then add("status|"..s.tone.."|"..t) end
    line(ph-320,240,100,pw-200)
    sfill();sb("host_close","CLOSE",false,true)
    up=sf.scene(table.concat(D,"\n")) and true or false
end

-- ---------------------------------------------------------------- server messages
local R={}
-- hello | range "<lo> <hi> <director>" {<placed model>}; hello asks for a sync
local function server_info(f)
    local g=sf.split(f[3] or ""," ",4)
    local lo,hi=uint(g[1],SCALE_HI),uint(g[2],SCALE_HI)
    if #g~=3 or not lo or not hi or lo<SCALE_LO or hi<lo or (g[3]~="0" and g[3]~="1") then return false end
    if #f>3+LIST_MAX then return false end
    local placed={}
    for k=4,#f do
        if not model_ok(f[k]) then return false end
        placed[#placed+1]=f[k]
    end
    srv={known=true,lo=lo,hi=hi,dir=g[3]=="1",placed=placed}
    return true
end
-- the server asks for the settings: sent, never written (the file is written on a change only)
function R.hello(f)
    if server_info(f)==false then return false end
    load()
    owe_sync=true
    if not flush() then arm(500) end
    return true
end
R.range=server_info
-- switch <0|1>: /ahz on | off typed, a change the player made
function R.switch(f)
    if #f~=3 or (f[3]~="0" and f[3]~="1") then return false end
    load()
    st.on=f[3]=="1"
    owe_write=true;owe_sync=true
    if not flush() then arm(500) end
    return true
end

-- ---------------------------------------------------------------- clicks
-- a slider's value from its detail, inside lo..hi
local function value(detail,lo,hi)
    local n=uint(detail,1000000)
    if not n or n<lo or n>hi then return nil end
    return n
end
local A={}
function A.on(d)
    if d~="on" and d~="off" then return end
    st.on=d=="on"
    changed()
end
function A.mode_s() if st.mode~="s" then st.mode="s";changed() end end
function A.mode_a() if st.mode~="a" then st.mode="a";changed() end end
local function general(field,spread)
    return function(d)
        local n=spread and value(d,0,SPREAD_MAX) or value(d,span(st[field],srv.lo,srv.hi))
        if not n then return end
        st[field]=n
        if field=="min" and st.max<n then st.max=n end
        if field=="max" and st.min>n then st.min=n end
        changed()
    end
end
A.mean=general("mean")
A.spread=general("spread",true)
A.min=general("min")
A.max=general("max")
function A.l_models(d)
    local p=sf.split(d," ",4)
    local n,rev=uint(p[2],LIST_MAX),uint(p[3],999999999)
    if #p~=3 or p[1]~="row" or not n or rev~=REV or not rows[n] then return end
    if sel==rows[n].m then sel=nil else sel=rows[n].m end   -- a second click deselects
end
-- the model's own row, made from the general values when it has none; nil when the list is full
local function own_row(m)
    local r=row_of(m)
    if r then return r end
    if #st.models>=MODELS_MAX then
        status={tone="bad",text="At most 24 models can have their own height."}
        return nil
    end
    r={m=m,mean=st.mean,spread=st.spread,min=st.min,max=st.max}
    st.models[#st.models+1]=r
    return r
end
-- the selected model's row: one field changed, min and max pushing each other as the general
-- pair does
local function modeled(field,spread)
    return function(d)
        if not sel then return end
        local n=spread and value(d,0,SPREAD_MAX) or value(d,span(shown(sel)[field],srv.lo,srv.hi))
        if not n then return end
        local r=own_row(sel)
        if not r then return end
        r[field]=n
        if field=="min" and r.max<n then r.max=n end
        if field=="max" and r.min>n then r.min=n end
        changed()
    end
end
A.tmean=modeled("mean")
A.tspread=modeled("spread",true)
A.tmin=modeled("min")
A.tmax=modeled("max")
function A.unmodel()
    local _,i=row_of(sel or "")
    if i then
        table.remove(st.models,i)
        if #st.extra>0 then st.models[#st.models+1]=table.remove(st.extra,1) end   -- as the file will read
        changed()
    end
end
-- ADD MODEL: the game's model picker, opened on the selected model
function A.pick()
    local ok,why=sf.model_pick("add",model_ok(sel) and sel or "")   -- a name it refuses would raise
    if not ok then
        status={tone="bad",text=why=="busy" and "Close the other picker first." or "The model picker is not available on this game."}
    end
end

return {
    open=function()
        up=true;status=nil
        load()
        local ok,why=sf.send(MAGIC.."\nget")
        if not ok then
            status={tone="bad",text=why=="offline" and "The server is not running Average Heighterizer."
                or "The server is busy: close this window and open it again in a moment."}
        end
        render()
    end,
    -- closing writes and sends a change still waiting for the timer
    close=function() up=false;flush() end,
    action=function(id,detail)
        if type(id)~="string" or not EN[id] or not A[id] then return end
        status=nil
        load()
        A[id](detail or "")
        render()
    end,
    message=function(payload)
        local f=sf.split(payload,"\n",3+LIST_MAX+1)
        if f[1]~=MAGIC or #f<2 then return end
        local h=R[f[2]]
        if h and h(f)~=false then render() end
    end,
    timer=function(id)
        if id~="flush" then return end
        armed=false
        if not flush() then arm(500) end
        render()
    end,
    -- a picked model: its own row (from the general values) and selected; one that has its row
    -- already is only selected
    model_pick=function(id,model)
        if id~="add" then return end
        local m=model_key(model)
        if not m then return end
        status=nil
        load()
        if row_of(m) then sel=m
        elseif own_row(m) then sel=m;changed() end
        render()
    end,
    model_pick_cancel=function(id) end,
}
