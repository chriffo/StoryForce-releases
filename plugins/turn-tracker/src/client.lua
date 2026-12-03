-- Turn Tracker: the client half, a director's remote control. Everything it does is a /turn
-- command line sent to the server part as "TT1\n<line>"; the server runs it through the same
-- code as the slash command, as this player (the acting actor), with the same director check.
-- So this window adds nothing a director could not type: it shows the order and who is near,
-- and turns clicks into those lines. It opens from the plugin manager, the ESC menu's Direct
-- list (ui.entry) or `plugin open turn_tracker`.
--
-- One ui.scene popup (codemp/game/sfp_scene.h), docked at the right so the scene stays in view,
-- with three tabs: TURNS (who is up, NEXT TURN, who comes next), ADD (tick the people near you,
-- add a thing) and MORE (the once-a-scene controls). Coordinates are TENTHS of a virtual 640x480
-- unit, panel-local, and always whole numbers (// never /). The panel is as tall as the tab
-- needs; the host centres it vertically. A document must be valid or the plugin fails, so every
-- piece of text from the server passes through text() / long() and every rectangle is computed
-- here, inside the panel, by construction. Only open and action may open the window; a message
-- only refreshes it (`up`). The lists are ui.widgets lists: a click on a list names its row and
-- the list's revision, and a click on a list that changed since it was drawn is dropped.
--
-- The host's `seg|b` buttons are drawn at one large size, so every button here is a small PLATE
-- instead: a clickable `white` sprite with a label centred on it (plates()). NEXT TURN is the one
-- large, filled plate.

local MAGIC="TT1"
local W=2100
local HMIN,HMAX=400,4120          -- SFP_SCENE_H_MIN; the tallest this window gets
local X0,CW=170,1760              -- the content column
local XR=X0+CW
local TOP=360                     -- the tab row, under the title (no subtitle)
local Y0=TOP+320                  -- tab content starts here
local BOTTOM=300                  -- from the last content to the panel's bottom (the host's marker)
local PH=200                      -- a small plate's height
local PSC=44                      -- ...its label scale
local PPAD=50                     -- ...its label's side padding
local GAP=100                     -- between plates
local P_TONE,P_ON="FFFFFF17","FFFFFF33"   -- a plate; a chosen one
local MAXN=24

local up=false
local tab="turns"                 -- turns | add | more
local state={cur=0,list={},passing=false,byuid={},byactor={}}  -- list {k=, pin=, uid=, actor=, name=}
local near=nil                    -- {p={...},n={...}} rows {actor=, k=, name=}; nil = not asked yet
local selu=nil                    -- the uid of the selected order entry (the current one too)
local pinask=nil                  -- the uid PIN... was pressed for (the strip asks where)
local confirm=nil                 -- {what="clear"}
local note=nil                    -- {tone=, text=}: the message row over the tab
local pinmode="none"              -- ADD A THING pins it: none | aim | here
local moving=nil                  -- the uid the Move dialog is for
local EN={}                       -- action ids enabled in the last document
local SHOWN={}                    -- list key -> {rev=, sig=, items=}
local REV=0
local LS=nil                      -- the host takes a list's text scale (sf.scene_supports("listscale"))
local RH=200                      -- list row height (190 with the smaller row text)

-- ---------------------------------------------------------------- text
local function text(s,max)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,max or 96)
    if t=="" then return nil end
    return t
end
local function t0(s,max) return text(s,max) or "" end
-- sf.clean stops at 96 bytes; a paragraph and the message row hold more, so they are cleaned the
-- same way here: a byte outside 32..126, | and ^ become spaces, runs of spaces collapse, none at
-- either end, at most max bytes
local function long(s,max)
    if type(s)~="string" then return nil end
    local out,n,space={},0,false
    for i=1,#s do
        local b=string.byte(s,i)
        if b<32 or b>126 or b==124 or b==94 then b=32 end
        if b==32 then space=n>0
        else
            if space then
                if n+2>max then break end
                n=n+1;out[n]=" ";space=false
            elseif n+1>max then break end
            n=n+1;out[n]=string.char(b)
        end
    end
    if n==0 then return nil end
    return table.concat(out)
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
-- an actor handle as the server sends it: a<digits>_<[a-z0-9]>, at most 24 bytes
local function handle(s)
    if type(s)~="string" or #s<4 or #s>24 or string.byte(s,1)~=97 then return nil end
    for i=2,#s do
        local b=string.byte(s,i)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57) or b==95) then return nil end
    end
    return s
end

-- ---------------------------------------------------------------- measuring (font 2)
-- Glyph advances of font 2 (stock ergoec.fontdat) for bytes 32..126, stored as 48 + advance (the
-- table Wander Library measures with). Widths are over-estimated by 6 % and rounded up, so a
-- plate is never narrower than its label; the label is centred on it either way.
local ADV="656::><3669:5556::::::::::559:98=<;:<:9<<58;9>==:=;99<;?:::656:769:8:96::5695>::::676:9>:98595:"
local ADVN={}
for c=32,126 do ADVN[c]=string.byte(ADV,c-31)-48 end
local function advances(s)
    local n=0
    for i=1,#s do n=n+(ADVN[string.byte(s,i)] or 12) end
    return n
end
-- width of s in tenths at scale (percent)
local function textw(s,scale) return (advances(s)*scale*106+999)//1000 end
-- the font's line height and a paragraph's row pitch (x1.2), tenths, a little generous
local function lineh(scale) return (230*scale+99)//100 end
local function pitch(scale) return (276*scale+99)//100 end
-- from a txt's y to the middle of its capitals (ergoec: ascender 17, capitals ~14 tall)
local function capmid(scale) return 140*scale//100 end
-- s shortened with "..." to at most maxw tenths
local function fit(s,scale,maxw)
    if textw(s,scale)<=maxw then return s end
    local room=maxw*1000-advances("...")*scale*106
    local n,last=0,0
    for i=1,#s do
        n=n+(ADVN[string.byte(s,i)] or 12)
        if n*scale*106<=room then last=i else break end
    end
    while last>0 and string.byte(s,last)==32 do last=last-1 end
    if last==0 then return "..." end
    return string.sub(s,1,last).."..."
end
-- how many rows a paragraph of s takes at scale in a box w wide (greedy by words, as the host
-- wraps; a word wider than the box is broken)
local function rows_of(s,scale,w)
    local rows,cur,word=1,0,0
    local sp=ADVN[32]*scale*106
    local room=w*1000
    local function put()
        if word==0 then return end
        if cur==0 then cur=word
        elseif cur+sp+word<=room then cur=cur+sp+word
        else rows=rows+1;cur=word end
        while cur>room do rows=rows+1;cur=cur-room end
        word=0
    end
    for i=1,#s do
        local b=string.byte(s,i)
        if b==32 then put() else word=word+(ADVN[b] or 12)*scale*106 end
    end
    put()
    return rows
end

local function send(line)
    if not sf.send(MAGIC.."\n"..line) then
        note={tone="bad",text="The server is not running Turn Tracker."}
        return false
    end
    return true
end

-- ---------------------------------------------------------------- the order
local function count() return #state.list end
-- turns from now of entry i: 0 is now, 1 next
local function place(i)
    local n=#state.list
    if n==0 or state.cur<1 then return 0 end
    return (i-state.cur)%n
end
local function label(p) return p==0 and "NOW" or p==1 and "NEXT" or ""..p end
local function index_of(uid)
    local e=uid and state.byuid[uid]
    if not e then return nil end
    for i,x in ipairs(state.list) do if x==e then return i end end
    return nil
end
local function kind_word(e)
    if e.k=="p" then return "player" elseif e.k=="n" then return "NPC" end
    return "thing"
end

-- ---------------------------------------------------------------- document
local D={}
local function add(s) D[#D+1]=s end
local function tx(key,x,y,w,align,tone,s,scale,font)
    local t=text(s)
    if t then add("txt|"..key.."|"..x.."|"..y.."|"..w.."|"..align.."|"..(font or 2).."|"..(scale or 50).."|"..tone.."|"..t) end
end
local function para(key,x,y,w,h,tone,s,scale)
    local t=long(s,480)
    if t then add("para|"..key.."|"..x.."|"..y.."|"..w.."|"..h.."|l|2|"..(scale or 50).."|"..tone.."|"..t) end
end
-- a sprite; clickable when it has an action and no d flag
local function spr(key,x,y,w,h,sprite,tone,act,flags)
    if act~="" and string.byte(flags,#flags)~=100 then EN[act]=true end   -- flags "" | h | d | hd
    add("spr|"..key.."|"..x.."|"..y.."|"..w.."|"..h.."|"..sprite.."|"..tone.."|"..act.."|"..flags)
end
local function rule(x,y,len,tone) add("rule|"..x.."|"..y.."|"..len.."|h|"..tone) end
local function line(x,y,w,h) add("line|"..x.."|"..y.."|"..w.."|"..(h or 200)) end
local function sg(w) add("seg|g|"..w) end
-- a toggle (ui.widgets) with no label of its own
local function so(act,on)
    EN[act]=true
    add("seg|o|"..act.."|"..(on and "1" or "0").."|1|")
end

-- One plate: the sprite (lifts on hover; dimmed and dead when off) and its label centred on it.
local function plate(x,y,w,h,act,lab,scale,ltone,ptone,on)
    spr("",x,y,w,h,"white",ptone or P_TONE,act,on and "h" or "d")
    tx("",x,y+h//2-capmid(scale),w,"c",on and (ltone or "field") or "muted",lab,scale)
end
local function plate_w(lab,scale) return textw(lab,scale)+2*PPAD end
-- Plates left to right (align "l") or ending at x1 (align "r") inside [x0, x1], GAP apart, h
-- tall at y. items {act=, label=, tone=<label tone>, plate=<plate tone>, on=<false: dimmed>}.
-- The label scale steps down from `scale` until the row fits (never below 34), so a row never
-- wraps and never leaves the column. Returns the x where the row starts.
local function plates(x0,x1,y,h,items,scale,align)
    local sc=scale
    local total
    while true do
        total=0
        for k,it in ipairs(items) do total=total+plate_w(it.label,sc)+(k>1 and GAP or 0) end
        if total<=x1-x0 or sc<=34 then break end
        sc=sc-2
    end
    local x=align=="r" and math.max(x0,x1-total) or x0
    local first=x
    for _,it in ipairs(items) do
        if x>=x1 then break end
        local w=math.min(plate_w(it.label,sc),x1-x)
        plate(x,y,w,h,it.act,it.label,sc,it.tone,it.plate,it.on~=false)
        x=x+w+GAP
    end
    return first
end
-- A list (ui.widgets) of rows at y, h tall. rows: {item=, tone=, text=, right=, check=}; items
-- stand for what a click means. The revision moves on when the rows stand for different things
-- (sig), so a click made on an older list is dropped.
local function list(key,y,h,rows,sig,sel,show)
    local old=SHOWN[key]
    local rev
    if old and old.sig==sig then rev=old.rev else REV=REV+1;rev=REV end
    local items={}
    for k,r in ipairs(rows) do items[k]=r.item end
    SHOWN[key]={rev=rev,sig=sig,items=items}
    EN[key]=true
    add("spr||"..X0.."|"..y.."|"..CW.."|"..h.."|white|FFFFFF09||")
    add("list|"..key.."|"..X0.."|"..y.."|"..CW.."|"..h.."|"..RH.."|"..(sel or 0).."|"..(show or 0).."|"..rev..(LS and "|55" or ""))
    for _,r in ipairs(rows) do
        add("row|"..r.tone.."|"..t0(r.text,96).."|"..t0(r.right,48).."||||"..(r.check~=nil and ("|"..(r.check and "1" or "0")) or ""))
    end
end
-- a small section label
local function heading(y,s) tx("",X0,y,CW,"l","muted",s,40) end

-- the message row: a result or a refusal, until the next click. Shown whole (up to 9 rows).
local NSC=44
local function note_row(y)
    if not note then return y end
    local okw=plate_w("OK",PSC)
    local pw=CW-120-okw-60
    local rows=math.min(9,rows_of(note.text,NSC,pw))
    local ph=lineh(NSC)+(rows-1)*pitch(NSC)+20
    local h=math.max(PH+80,ph+80)
    spr("",X0,y,CW,h,"white",note.tone=="bad" and "FF665C24" or "FFFFFF10","","")
    para("",X0+60,y+40,pw,h-60,note.tone=="bad" and "bad" or "text",note.text,NSC)
    plate(XR-40-okw,y+40,okw,PH,"note_ok","OK",PSC,"field",P_TONE,true)
    return y+h+130
end

-- TURNS / ADD / MORE: text plates, the open one in the accent with a short rule under it
local function tabs()
    local function one(x,id,lab)
        local on=tab==id
        local tw=textw(lab,50)
        spr("",x,TOP,tw+80,200,"white","FFFFFF00","tab_"..id,"h")
        tx("",x,TOP+30,tw+80,"c",on and "accent" or "muted",lab,50)
        if on then rule(x+40,TOP+170,tw,"accent") end
        return x+tw+80
    end
    local x=one(X0-40,"turns","TURNS")
    one(x+20,"add","ADD")
    one(XR-textw("MORE",50)-40,"more","MORE")
end

-- TURNS: the NOW card, BACK and NEXT TURN, then UP NEXT (the order from the next turn round to
-- the one before now) and, under it, the selected entry's actions
local SELH=PH+120+PH               -- the selection area: its label line and its strip
local function selection(y)
    local i=index_of(selu)
    local yb=y+PH+120
    if not i then
        tx("",X0,y+PH//2-capmid(40),CW,"l","muted","Click a name to move or remove it",40)
        plates(X0,XR,yb,PH,{{act="go_add",label="+ ADD"}},PSC,"l")
        return
    end
    local e,p,n=state.list[i],place(i),count()
    if pinask==e.uid and e.k=="f" then
        tx("",X0,y+PH//2-capmid(42),CW,"l","field",fit("Pin "..e.name.." where?",42,CW),42)
        plates(X0,XR,yb,PH,{{act="s_pinaim",label="WHERE I AIM"},{act="s_pinhere",label="WHERE I STAND"},{act="s_pincancel",label="CANCEL"}},PSC,"l")
        return
    end
    -- the label line: who, and at the right what changes the entry itself
    local right={}
    if e.k=="f" then right[#right+1]=e.pin and {act="s_unpin",label="UNPIN"} or {act="s_pin",label="PIN..."} end
    right[#right+1]={act="s_remove",label="REMOVE",tone="bad"}
    local rx=plates(X0+600,XR,y,PH,right,PSC,"r")
    tx("",X0,y+PH//2-capmid(42),rx-X0-60,"l","field",fit(e.name,42,rx-X0-60-textw(" - "..kind_word(e),42)).." - "..kind_word(e),42)
    -- the strip: where it goes in the order (nothing for the current entry)
    local strip={}
    if p>0 then strip[#strip+1]={act="s_turn",label="THEIR TURN"} end
    if p>=2 then strip[#strip+1]={act="s_up",label="UP"} end
    if p>=1 and p<n-1 then strip[#strip+1]={act="s_down",label="DOWN"} end
    if p>0 and n>2 then strip[#strip+1]={act="s_move",label="MOVE..."} end
    if #strip>0 then plates(X0,XR,yb,PH,strip,PSC,"l") end
end
local function turns_tab(y)
    local n=count()
    if n==0 then
        local s="The order is empty. Tick the people near you on the ADD tab, or add a thing that takes a turn."
        local ph=lineh(46)+(math.min(4,rows_of(s,46,CW))-1)*pitch(46)+20
        para("",X0,y,CW,ph,"muted",s,46)
        y=y+ph+140
        plates(X0,XR,y,PH,{{act="go_add",label="+ ADD"}},PSC,"l")
        return y+PH
    end
    local e=state.list[state.cur]
    -- the NOW card: a click selects (or puts away) the current entry
    local CH=440
    local cs=selu==e.uid
    spr("",X0,y,CW,CH,"white",cs and "FFFFFF1E" or "FFFFFF0F","now","h")
    if cs then spr("",X0,y,24,CH,"white","accent","","") end
    spr("",X0+70,y+120,200,200,"turn_now","accent","","")
    tx("",X0+330,y+90,CW-390,"l","muted","NOW - "..string.upper(kind_word(e)),40)
    para("",X0+330,y+190,CW-390,190,"text",e.name,70)
    y=y+CH+150
    -- BACK and NEXT TURN
    local CTAH=280
    local bw=plate_w("< BACK",48)+40
    plate(X0,y,bw,CTAH,"back","< BACK",48,"field",P_TONE,true)
    spr("",X0+bw+GAP,y,CW-bw-GAP,CTAH,"white","accent","next","h")
    tx("",X0+bw+GAP,y+CTAH//2-capmid(60),CW-bw-GAP,"c","navy","NEXT TURN  >",60)
    y=y+CTAH+200
    -- UP NEXT: from the next turn on, a place and a name
    heading(y,"UP NEXT")
    y=y+180
    if n>=2 then
        local rows,sig,sel={},{},0
        for k=1,n-1 do
            local i=(state.cur-1+k)%n+1
            local x=state.list[i]
            rows[#rows+1]={item={uid=x.uid},tone="text",text=label(k).." "..x.name,right=(x.k=="f" and x.pin) and "pinned" or nil}
            sig[#sig+1]=x.uid
            if x.uid==selu then sel=k end
        end
        local vis=math.max(1,math.min(n-1,(HMAX-y-150-SELH-BOTTOM)//RH))
        list("order",y,vis*RH,rows,table.concat(sig,","),sel,sel>0 and sel or 1)
        y=y+vis*RH
    else
        tx("",X0+40,y+RH//2-capmid(44),CW-40,"l","muted","Nobody else is in the order.",44)
        y=y+RH
    end
    y=y+150
    selection(y)
    return y+SELH
end

-- ADD: quick adds, tick boxes for the people near you (and everyone already in the order), a thing
local function people_rows(kind)
    local rows,sig,seen={},{},{}
    for i,e in ipairs(state.list) do
        if e.k==kind and e.actor then
            seen[e.actor]=true
            rows[#rows+1]={item={actor=e.actor},tone="text",text=e.name,right=label(place(i)),check=true}
            sig[#sig+1]=e.actor.."+"
        end
    end
    for _,r in ipairs(near and near[kind] or {}) do
        if not seen[r.actor] then
            seen[r.actor]=true
            rows[#rows+1]={item={actor=r.actor},tone="muted",text=r.name,check=false}
            sig[#sig+1]=r.actor
        end
    end
    if #rows==0 then
        rows[1]={item={},tone="muted",text=near and (kind=="p" and "No other players near you." or "No NPCs near you.") or "Looking around you..."}
        sig[1]="-"
    end
    return rows,table.concat(sig,",")
end
local function add_tab(y)
    plates(X0,XR,y,PH,{{act="add_aim",label="AIMED AT"},{act="add_me",label="ME"},{act="add_all",label="EVERYONE HERE"}},PSC,"l")
    y=y+PH+200
    local pr,psig=people_rows("p")
    local nr,nsig=people_rows("n")
    local rest=180+180+180+200+180+PH+120+PH+BOTTOM   -- everything under the first list but the lists
    local total=math.max(2,(HMAX-y-rest)//RH)
    local np=math.min(#pr,math.max(1,total-math.min(#nr,total//2)))
    local nn=math.min(#nr,math.max(1,total-np))
    heading(y,"PLAYERS HERE")
    y=y+180
    list("here_p",y,np*RH,pr,psig)
    y=y+np*RH+180
    heading(y,"NPCS HERE")
    y=y+180
    list("here_n",y,nn*RH,nr,nsig)
    y=y+nn*RH+200
    heading(y,"A THING")
    y=y+180
    plates(X0,XR,y,PH,{{act="add_thing",label="+ ADD A THING...",on=count()<MAXN}},PSC,"l")
    y=y+PH+120
    tx("",X0,y+PH//2-capmid(40),400,"l","muted","Pin it",40)
    local function choice(id,lab)
        local on=pinmode==id
        return {act="pin_"..id,label=lab,tone=on and "accent" or "field",plate=on and P_ON or P_TONE}
    end
    plates(X0+300,XR,y,PH,{choice("none","NO"),choice("aim","AIM"),choice("here","HERE")},PSC,"l")
    return y+PH
end

-- MORE: the once-a-scene controls, a line each: what it is, what it does, its control
local function more_tab(y)
    local n=count()
    local LH=460
    local function item(y_,lab,desc,ltone,cw)
        tx("",X0,y_+90,CW-cw-60,"l",ltone or "text",lab,48)
        tx("",X0,y_+230,CW-cw-60,"l","muted",desc,40)
    end
    -- players ending their own turn
    item(y,"Players can end their turn","/turn done, for the player whose turn it is",nil,260)
    line(XR-260,y+LH//2-140,260,240);sg(60);so("passing",state.passing)
    y=y+LH
    local cw=plate_w("GO",PSC)
    item(y,"Back to top","The first entry's turn",nil,cw)
    plates(XR-cw,XR,y+LH//2-140,PH,{{act="start",label="GO",on=n>0}},PSC,"r")
    y=y+LH
    cw=plate_w("SHUFFLE",PSC)
    item(y,"Shuffle","A random order",nil,cw)
    plates(XR-cw,XR,y+LH//2-140,PH,{{act="shuffle",label="SHUFFLE",on=n>1}},PSC,"r")
    y=y+LH
    if confirm and confirm.what=="clear" and n>0 then
        cw=plate_w("CLEAR",PSC)+GAP+plate_w("KEEP",PSC)
        item(y,n==1 and "Clear the one entry?" or "Clear all "..n.." entries?","This cannot be undone.","bad",cw)
        plates(XR-cw,XR,y+LH//2-140,PH,{{act="clear_yes",label="CLEAR",tone="bad"},{act="clear_no",label="KEEP"}},PSC,"r")
    else
        cw=plate_w("CLEAR...",PSC)
        item(y,"Clear the order",n==1 and "Removes the one entry" or "Removes all "..n.." entries",nil,cw)
        plates(XR-cw,XR,y+LH//2-140,PH,{{act="clear",label="CLEAR...",tone="bad",on=n>0}},PSC,"r")
    end
    return y+LH-120
end

local function render()
    if not up then return end
    if LS==nil then
        LS=(sf.scene_supports and sf.scene_supports("listscale")) and true or false
        RH=LS and 190 or 200
    end
    D,EN={"SCN1","","title|TURNS"},{}
    local n=count()
    local e=state.list[state.cur]
    add("mini|accent|1|TURNS")
    if e then
        add("mini|text|0|"..t0(e.name,24))
        if n>1 then
            local t=text("> "..state.list[state.cur%n+1].name,24)
            if t then add("mini|muted|0|"..t) end
        end
    end
    local key=sf.open_key and sf.open_key()
    if type(key)=="string" and text(key,15) then add("mini|muted|0|"..text(key,15)) end
    tabs()
    local y=note_row(Y0)
    if tab=="add" then y=add_tab(y)
    elseif tab=="more" then y=more_tab(y)
    else y=turns_tab(y) end
    D[2]="panel|"..W.."|"..math.max(HMIN,math.min(HMAX,y+BOTTOM)).."|r"
    up=sf.scene(table.concat(D,"\n")) and true or false
end

-- ---------------------------------------------------------------- server messages
local R={}
-- state <cur> <n> <passing> {<k><pin> <uid> <actor|-> <name>}
function R.state(f)
    local cur,n=uint(f[3],MAXN),uint(f[4],MAXN)
    if not cur or not n or (f[5]~="0" and f[5]~="1") or #f~=5+n or cur>n or (n>0 and cur==0) then return false end
    local list,byuid,byactor={},{},{}
    for k=1,n do
        local p=sf.split(f[5+k]," ",4)
        local kind,pin=string.sub(p[1] or "",1,1),string.sub(p[1] or "",2)
        local uid=uint(p[2] or "",999999)
        local a,name=p[3]=="-" and "-" or handle(p[3]),text(p[4],28)
        if #p~=4 or (kind~="p" and kind~="n" and kind~="f") or (pin~="0" and pin~="1") or not uid or byuid[uid] or not a or not name then return false end
        local e={k=kind,pin=pin=="1",uid=uid,actor=a~="-" and a or nil,name=name}
        list[k]=e;byuid[uid]=e
        if e.actor then byactor[e.actor]=e end
    end
    state={cur=cur,list=list,passing=f[5]=="1",byuid=byuid,byactor=byactor}
    if selu and not byuid[selu] then selu=nil end
    if pinask and (pinask~=selu or byuid[pinask].k~="f" or byuid[pinask].pin) then pinask=nil end
    if n==0 and confirm then confirm=nil end
    return true
end
-- near {<actor> <k> <name>}: players then NPCs, nearest first
function R.near(f)
    if #f>2+28 then return false end
    local got={p={},n={}}
    for k=3,#f do
        local p=sf.split(f[k]," ",3)
        local a,name=handle(p[1]),text(p[3],28)
        if #p~=3 or not a or not name or (p[2]~="p" and p[2]~="n") then return false end
        local l=got[p[2]]
        l[#l+1]={actor=a,k=p[2],name=name}
    end
    near=got
    return true
end
-- say <tone> <text>
function R.say(f)
    local tone=f[3]
    if #f~=4 or (tone~="muted" and tone~="bad" and tone~="accent") then return false end
    local t=long(f[4],400)
    if not t then return false end
    note={tone=tone,text=t}
    return true
end

-- ---------------------------------------------------------------- clicks
-- "row <n> <rev>" -> n, rev; or nil
local function row_detail(detail)
    local f=sf.split(detail or ""," ",4)
    if #f~=3 or f[1]~="row" then return nil end
    local n,rev=uint(f[2],999),uint(f[3],999999999)
    if not n or not rev then return nil end
    return n,rev
end
-- what row n of list `key` stood for when it was drawn, or nil (not on screen, or changed since)
local function clicked(key,n,rev)
    local s=SHOWN[key]
    if not s or not EN[key] then return nil end
    if s.rev~=rev then note={tone="muted",text="The list had changed: nothing done."};return nil end
    return s.items[n]
end
local function goto_tab(t)
    tab=t;confirm=nil
    if t=="add" then send("near")
    elseif t=="more" then send("watch more")
    else send("watch turns") end
end

-- the selected entry's index and its #uid for the server (never a number: the order may have
-- moved since this window last drew it, by another director or a push still on its way)
local function sel()
    local i=index_of(selu)
    if not i then selu=nil;return nil end
    return i,"#"..selu
end
local A={}
function A.tab_turns() goto_tab("turns") end
function A.tab_add() goto_tab("add") end
function A.tab_more() goto_tab("more") end
function A.go_add() goto_tab("add") end
function A.note_ok() note=nil end
function A.next() send("next") end
function A.back() send("back") end
function A.start() send("start") end
function A.shuffle() send("shuffle") end
function A.clear() confirm={what="clear"} end
function A.clear_yes() confirm=nil;if send("clear") then selu=nil end end
function A.clear_no() confirm=nil end
function A.add_aim() send("add") end
function A.add_me() send("add me") end
function A.add_all() send("addall") end
function A.pin_none() pinmode="none" end
function A.pin_aim() pinmode="aim" end
function A.pin_here() pinmode="here" end
function A.add_thing()
    if not sf.input("thing","A thing that takes a turn (Console, The Door)","",24) then note={tone="bad",text="The text box could not open."} end
end
-- the NOW card: select the current entry, or put the selection away
function A.now()
    local e=state.list[state.cur]
    if not e then return end
    if selu==e.uid then selu=nil else selu=e.uid end
end
function A.s_turn() local _,r=sel();if r then send("goto "..r) end end
function A.s_up() local _,r=sel();if r then send("earlier "..r) end end
function A.s_down() local _,r=sel();if r then send("later "..r) end end
function A.s_move()
    local i=sel()
    if not i then return end
    moving=selu
    if not sf.input("moveto","Move "..state.list[i].name.." to place (1 is next)","",2) then moving=nil;note={tone="bad",text="The text box could not open."} end
end
function A.s_pin() if sel() then pinask=selu end end
function A.s_pinaim() local _,r=sel();if r then send("pin "..r) end end
function A.s_pinhere() local _,r=sel();if r then send("pin "..r.." here") end end
function A.s_pincancel() end
function A.s_unpin() local _,r=sel();if r then send("unpin "..r) end end
function A.s_remove() local _,r=sel();if r and send("remove "..r) then selu=nil end end

-- a click on a row: select an order entry (again: put it away), tick or untick a person
local function row_click(key,detail)
    local n,rev=row_detail(detail)
    if not n then return end
    local it=clicked(key,n,rev)
    if not it then return end
    if key=="order" and it.uid then
        if selu==it.uid then selu=nil else selu=it.uid end
    elseif (key=="here_p" or key=="here_n") and it.actor then
        local e=state.byactor[it.actor]
        if e and index_of(e.uid) then send("remove #"..e.uid) else send("add @"..it.actor) end
    end
end
local LISTS={order=true,here_p=true,here_n=true}
local KEEPC={clear=true}          -- the click that asks keeps the question up

local TYPED={}
function TYPED.thing(v)
    local t=text(v,24)
    if t then send("addthing "..pinmode.." "..t);return end
    note={tone="bad",text="Nothing usable typed."}
end
function TYPED.moveto(v)
    local uid=moving
    moving=nil
    local i=index_of(uid)
    local p=uint(sf.clean(v or "",8),MAXN)
    if not i then return end
    if not p or p<1 or p>=count() then note={tone="bad",text="Type a place from 1 to "..(count()-1).." (1 is next)."};return end
    send("moveto #"..uid.." "..p)
end

return {
    open=function()
        up=true;note=nil;confirm=nil;pinask=nil
        send("state")
        if tab=="add" then send("near") elseif tab=="more" then send("watch more") end
        render()
    end,
    -- closed (not minimised: a pill still shows the turn): the server stops pushing to it
    close=function() up=false;sf.send(MAGIC.."\nwatch off") end,
    action=function(id,detail)
        if type(id)~="string" or not EN[id] then return end
        note=nil
        if not KEEPC[id] then confirm=nil end
        if id~="s_pin" then pinask=nil end
        if LISTS[id] then row_click(id,detail)
        elseif id=="passing" then send(detail=="off" and "passing off" or detail=="on" and "passing on" or (state.passing and "passing off" or "passing on"))
        elseif A[id] then A[id]() end
        render()
    end,
    text=function(id,v) if TYPED[id] then TYPED[id](v);render() end end,
    text_cancel=function(id) if id=="moveto" then moving=nil end end,
    message=function(payload)
        local f=sf.split(payload,"\n",40)
        if f[1]~=MAGIC or #f<2 then return end
        local h=R[f[2]]
        if h and h(f)~=false then render() end
    end,
}
