-- My Room: the client half, the window. It holds no authority: everything it shows comes from
-- the server half over the MR1 messages (server.lua documents them), every click is a request
-- the server checks again, and every request names the record version the window showed, so an
-- action on a room that changed meanwhile is refused and the window refreshed, as the native
-- room panel did with its version token. Replies carry the generation of the request they
-- answer; a reply to an older request than the latest of its kind is dropped, so a slow answer
-- can never overwrite a newer selection.
--
-- One ui.scene popup (codemp/game/sfp_scene.h): coordinates are TENTHS of a virtual 640x480
-- unit, panel-local; a document must be valid or the plugin fails, so every text from the
-- server passes through text() and every rectangle is computed here, inside the panel. Only
-- open, action and command may open the window; a message only refreshes it.
--
-- It opens from the plugin manager (ui.entry), `plugin open my_room`, or `plugin do my_room
-- <word>` (ui.command): `home` enters or creates your room, `leave` leaves it, anything else
-- opens the window. Everything here also works typed (/room) or at a doorway without it.

local MAGIC="MR1"
local W,H=6000,4400
local LX,LW=150,1900              -- left: the room list
local RX,RW=2250,3600             -- right: the selected room
local HALF=1750                   -- a half of the right side (two lists side by side)
local TOP=480
-- rows a page are the player's own sf_resultsperpage, which the server caps: room rows at 12 (one
-- message), people and admin rows at 8 (these columns)
local ROWS=12
local SROWS=8
local BODY=1100                   -- where a section's content starts
local ROLEW={[0]="Visitor","Room Admin","Owner"}
local STATUSW={[0]="Open","Invite","Locked"}
local FILTERS={"mine","shared","visit"}
local FILTERW={mine="MY ROOMS",shared="SHARED",visit="VISIT"}
local EMPTY={
    mine="Create your personal room in the Home Map room area.",
    shared="No matching rooms are available. Rooms shared with you or inviting you appear here.",
    visit="No matching rooms are available. Open rooms appear while their owners are online.",
}
local AVAILW={[0]="Select your own character on the Home Map to use rooms.",[2]="Rooms are not available on this map.",
    [3]="Complete the room bounds and at least one doorway pair."}
local TOOLS={{"models","MODELS"},{"lights","LIGHTS"},{"sounds","SOUNDS"},{"effects","EFFECTS"},
    {"screens","SCREENS"},{"signs","SIGNS"},{"manage","MANAGE"},{"shapes","WALLS / SHAPES"}}

local up=false
local gv,gr,gm,gp=0,0,0,0         -- the latest generation asked for: list, room, members, people
local S={avail=-1,cur=0,def=0,filter="mine",page=1,pages=1,total=0,area="",rows={}}
local sel=nil                     -- the selected room id
local room=nil                    -- {id,role,status,ver,inside,build,online,here,name,owner,inv}
local tab="room"                  -- room | invites | admins | owner | design
local people={page=1,pages=1,rows={},asked=false}       -- rows {a=,char=,name=}
local members={room=0,page=1,pages=1,total=0,rows={}}   -- rows {char=,name=}
local person,admin,invite=nil,nil,nil   -- the picked person ({a,char,name}), admin (char), invitation (char)
local keep=true                   -- OWNERSHIP: keep me as a Room Admin
local offer=nil                   -- {room,token,name,from}: a room offered to this player
local status=nil                  -- {tone=, text=}
local confirm=nil                 -- an action that asks twice ("reset")
local EN={}                       -- actions enabled in the last document

-- ---------------------------------------------------------------- text
local function uint(s,max)
    if type(s)~="string" or #s<1 or #s>10 or (#s>1 and string.byte(s,1)==48) then return nil end
    local n=0
    for i=1,#s do
        local b=string.byte(s,i)
        if b<48 or b>57 then return nil end
        n=n*10+b-48
    end
    if n>(max or 2147483646) then return nil end
    return n
end
local function trim(s)
    if type(s)~="string" then return "" end
    local a,b=1,#s
    while a<=b and string.byte(s,a)==32 do a=a+1 end
    while b>=a and string.byte(s,b)==32 do b=b-1 end
    return string.sub(s,a,b)
end
-- scene TEXT (printable ASCII without | and ^, no space at either end), or nil
local function text(s,max)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,max or 96)
    if t=="" then return nil end
    return t
end
-- at most n bytes, the end replaced by "..." when cut
local function cut(s,n)
    local t=text(s)
    if not t or #t<=n then return t end
    return (text(string.sub(t,1,n-3)) or "").. "..."
end
local function handle(s)
    if type(s)~="string" or #s<4 or #s>24 or string.byte(s,1)~=97 then return nil end
    for i=2,#s do
        local b=string.byte(s,i)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57) or b==95) then return nil end
    end
    return s
end

-- ---------------------------------------------------------------- requests
local function req(...)
    if not sf.send(MAGIC.."\n"..table.concat({...},"\n")) then
        status={tone="bad",text="The server is not running My Room."}
        return false
    end
    return true
end
local function sync() gv=gv+1 req("sync",""..gv,S.filter,""..S.page) end
local function ask_room() if sel then gr=gr+1 req("sel",""..gr,""..sel) end end
local function ask_people() gp=gp+1 people.asked=true req("ppl",""..gp,""..people.page) end
local function ask_members() if sel then gm=gm+1 req("mem",""..gm,""..sel,""..members.page) end end
local function act(verb,id,ver,x,y)
    status=nil
    return req("act",verb,id and (""..id) or "",ver and (""..ver) or "",x or "",y or "")
end
local function need_people() return tab=="invites" or tab=="admins" or tab=="owner" end
local function tab_ok(t)
    local ro=room and room.role or 0
    if t=="invites" or t=="design" then return ro>=1 end
    if t=="admins" or t=="owner" then return ro==2 end
    return true
end

-- ---------------------------------------------------------------- document
local D={}
local function add(s) D[#D+1]=s end
local function tx(key,x,y,w,align,tone,s,scale)
    local t=text(s)
    if t then add("txt|"..key.."|"..x.."|"..y.."|"..w.."|"..align.."|2|"..(scale or 50).."|"..tone.."|"..t) end
end
-- a paragraph of this file's own text (never the server's: it does not pass text())
local function para(x,y,w,h,s,scale) add("para||"..x.."|"..y.."|"..w.."|"..h.."|l|2|"..(scale or 45).."|field|"..s) end
local function line(x,y,w,h) add("line|"..x.."|"..y.."|"..w.."|"..(h or 220)) end
local function st(tone,s,scale) local t=text(s) if t then add("seg|t|2|"..(scale or 50).."|"..tone.."|"..t) end end
local function sg(w) add("seg|g|"..w) end
local function sfill(tone) add("seg|f|"..(tone or "00000000")) end
local function sb(id,on,label,primary)
    if on then EN[id]=true end
    add("seg|b|"..id.."|"..(primary and "p" or "m").."|"..(on and "1" or "0").."|"..label)
end
local function head(x,y,w,label) line(x,y,w,200) st("accent",label,55) sg(40) sfill("FFFFFF33") end
local function row_box(key,x,y,w,on,id) add("spr|"..key.."|"..x.."|"..y.."|"..w.."|185|white|"..(on and "FFFFFF2E" or "FFFFFF0C").."|"..id.."|h") EN[id]=true end

local function tag(r)
    if S.filter=="visit" then return cut(r.owner,18) end
    if r.role==2 then return "OWNER" elseif r.role==1 then return "ADMIN" elseif r.inv then return "INVITED" end
    return STATUSW[r.status]
end
local function left()
    line(LX,TOP,LW,220)
    for i,f in ipairs(FILTERS) do
        if i>1 then sg(50) end
        sb("f_"..f,S.filter~=f,FILTERW[f],S.filter==f)
    end
    local y=TOP+300
    if S.avail==-1 then tx("",LX,y,LW,"l","muted","Asking the server...")
    elseif #S.rows==0 and S.avail==1 then para(LX,y,LW,700,EMPTY[S.filter]) end
    for i,r in ipairs(S.rows) do
        local yy=y+(i-1)*200
        row_box("l"..i,LX,yy,LW,r.id==sel,"r_"..i)
        local mark=(r.id==S.cur and ">" or "")..(r.id==S.def and "*" or "")
        if mark~="" then tx("l"..i,LX+40,yy+25,1,"l","accent",mark,48) end
        tx("l"..i,LX+190,yy+25,LW-700,"l",r.id==sel and "accent" or "text",cut(r.name,22),48)
        tx("l"..i,LX+LW-40,yy+40,1,"r","muted",tag(r),40)
    end
    y=TOP+300+ROWS*200+20
    line(LX,y,LW,220)
    sb("pg_prev",S.page>1,"<") sg(40) st("muted","page "..S.page.."/"..S.pages,45) sg(40) sb("pg_next",S.page<S.pages,">")
    sfill() sb("refresh",true,"REFRESH")
end

-- a list of up to SROWS clickable rows in a column; picked = the row's key that is chosen
local function rows_list(key,x,y,w,list,picked,label)
    for i,r in ipairs(list) do
        if i>SROWS then break end
        local yy=y+(i-1)*200
        local on=picked~=nil and picked==r.pick
        row_box(key..i,x,yy,w,on,key.."_"..i)
        tx(key..i,x+40,yy+25,w-80,"l",on and "accent" or "text",cut(label(r),34),48)
    end
end
local function people_list(x,y,w)
    if not people.asked or #people.rows==0 then
        tx("",x,y,w,"l","muted",people.asked and "No other online characters found." or "Asking the server...",45)
    end
    for _,p in ipairs(people.rows) do p.pick=p.a..":"..p.char end
    rows_list("p",x,y,w,people.rows,person and (person.a..":"..person.char),function(p) return p.name.."  #"..p.char end)
    line(x,y+SROWS*200+20,w,220)
    sb("pp_prev",people.page>1,"<") sg(30) st("muted",people.page.."/"..people.pages,45) sg(30) sb("pp_next",people.page<people.pages,">")
    sfill() sb("pp_refresh",true,"REFRESH")
end

local function sec_room()
    local r,ro=room,room.role
    head(RX,BODY,RW,"ROOM SETTINGS")
    line(RX,BODY+260,RW,220)
    st("muted","Name:",50) sg(40) st("text",cut(r.name,40),50) sfill() sb("rename",ro>0,"RENAME...")
    line(RX,BODY+520,RW,220)
    st("muted","Status:",50) sg(40)
    if ro>0 then
        for s=0,2 do
            if s>0 then sg(40) end
            sb("st_"..s,r.status~=s,string.upper(STATUSW[s]),r.status==s)
        end
    else st("text",STATUSW[r.status],50) end
    para(RX,BODY+780,RW,520,"Open welcomes visitors while the owner is online. Invite admits invited characters for this session. Locked keeps the room private.")
    line(RX,BODY+1340,RW,220)
    if r.inside then sb("leave",true,"LEAVE ROOM",true) else sb("enter",r.here,"ENTER ROOM",true) end
    sg(80)
    sb("default",ro>0 and S.def~=r.id,S.def==r.id and "DEFAULT ROOM" or "SET AS DEFAULT")
    para(RX,BODY+1600,RW,420,"Receiving another room keeps your personal room. Choose your default here.")
    if ro==2 then
        line(RX,BODY+2100,RW,220)
        sb("reset",not r.inside,confirm=="reset" and "SURE? RESET" or "RESET CONTENTS",confirm=="reset")
        sg(60) st("muted","Starting furnishings again; everyone must be outside.",42)
    end
    if not r.here then tx("",RX,BODY+2400,RW,"l","bad","This room's area is not on this map.",45) end
end
local function sec_invites()
    head(RX,BODY,RW,"SESSION INVITES")
    tx("",RX,BODY+240,HALF,"l","field","ONLINE CHARACTERS",45)
    tx("",RX+RW-HALF,BODY+240,HALF,"l","field","INVITED",45)
    people_list(RX,BODY+460,HALF)
    local inv={}
    for _,v in ipairs(room.inv) do inv[#inv+1]={pick=v.char,char=v.char,name=v.name} end
    if #inv==0 then tx("",RX+RW-HALF,BODY+460,HALF,"l","muted","Nobody is invited.",45) end
    rows_list("i",RX+RW-HALF,BODY+460,HALF,inv,invite,function(v) return v.name end)
    line(RX,BODY+2320,HALF,220) sb("invite",true,"INVITE",true)
    line(RX+RW-HALF,BODY+2320,HALF,220) sb("revoke",true,"REVOKE")
    para(RX,BODY+2580,RW,240,"Invites expire when the invited character disconnects.",42)
end
local function sec_admins()
    head(RX,BODY,RW,"PERMANENT ROOM ADMINS")
    tx("",RX,BODY+240,HALF,"l","field","ONLINE CHARACTERS",45)
    tx("",RX+RW-HALF,BODY+240,HALF,"l","field","ROOM ADMINS",45)
    people_list(RX,BODY+460,HALF)
    local x=RX+RW-HALF
    local ready=members.room==room.id
    if ready and #members.rows==0 then tx("",x,BODY+460,HALF,"l","muted","This room has no permanent Room Admins.",42)
    elseif not ready then tx("",x,BODY+460,HALF,"l","muted","Loading this room's members.",42) end
    for _,m in ipairs(members.rows) do m.pick=m.char end
    if ready then rows_list("a",x,BODY+460,HALF,members.rows,admin,function(m) return m.name end) end
    line(x,BODY+460+SROWS*200+20,HALF,220)
    sb("ad_prev",ready,"PREV") sg(30) st("muted","Page "..members.page.." / "..members.pages,45) sg(30) sb("ad_next",ready,"NEXT")
    line(RX,BODY+2320,HALF,220) sb("addadmin",true,"ADD ADMIN",true)
    line(x,BODY+2320,HALF,220) sb("removeadmin",true,"REMOVE ADMIN")
    para(RX,BODY+2580,RW,240,"Admins can furnish and invite. Only the owner can change admins or ownership.",42)
end
local function sec_owner()
    head(RX,BODY,RW,"TRANSFER OWNERSHIP")
    para(RX,BODY+240,RW,420,"Choose an online character. They must accept before ownership changes. Their existing personal room is preserved.")
    people_list(RX,BODY+700,RW)
    line(RX,BODY+700+SROWS*200+280,RW,220)
    sb("keep",true,keep and "KEEP ME AS ADMIN: YES" or "KEEP ME AS ADMIN: NO") sfill() sb("offer",true,"OFFER OWNERSHIP",true)
end
local function sec_design()
    head(RX,BODY,RW,"ROOM FURNISHINGS")
    if not room.build then
        tx("",RX,BODY+280,RW,"l","field","Enter this room before designing its furnishings.",48)
        return
    end
    tx("",RX,BODY+280,RW,"l","field","Place and manage furnishings inside this room.",48)
    for i,t in ipairs(TOOLS) do
        local col,rowi=(i-1)%2,(i-1)//2
        line(RX+col*(RW//2),BODY+560+rowi*280,RW//2-100,220)
        sb("tl_"..t[1],true,t[2],true)
    end
    para(RX,BODY+1760,RW,420,"Use a panel or cube with BBox set to Auto to build a solid wall inside your room.",42)
end
local function right_room()
    local r=room
    tx("",RX,TOP,RW,"l","accent",cut(r.name,44),60)
    tx("",RX,TOP+190,RW,"l","muted",cut("Owner: "..r.owner..(r.online and " (online)" or "").." - "..ROLEW[r.role].." - "..STATUSW[r.status],90),42)
    line(RX,TOP+360,RW,220)
    local first=true
    for _,t in ipairs({{"room","ROOM"},{"invites","INVITES"},{"admins","ROOM ADMINS"},{"owner","OWNERSHIP"},{"design","DESIGN ROOM"}}) do
        if tab_ok(t[1]) then
            if not first then sg(50) end
            first=false
            sb("t_"..t[1],tab~=t[1],t[2],tab==t[1])
        end
    end
    if tab=="invites" then sec_invites() elseif tab=="admins" then sec_admins()
    elseif tab=="owner" then sec_owner() elseif tab=="design" then sec_design() else sec_room() end
end
local function right_empty()
    head(RX,BODY-400,RW,"YOUR PERSONAL ROOM")
    para(RX,BODY-140,RW,420,"Create your room in this Home Map's room area. Its furnishings belong to this character.")
    if S.area~="" then tx("",RX,BODY+380,RW,"l","field","Room area: "..S.area,50) end
    line(RX,BODY+640,RW,220)
    sb("create",S.avail==1,"CREATE / ENTER ROOM",true)
    if AVAILW[S.avail] then tx("",RX,BODY+940,RW,"l","bad",AVAILW[S.avail],48) end
end
local function right_offer()
    head(RX,BODY-400,RW,"ACCEPT THIS ROOM?")
    tx("",RX,BODY-120,RW,"l","text",cut(offer.name,60),55)
    tx("",RX,BODY+120,RW,"l","muted",cut("From "..offer.from,60),48)
    para(RX,BODY+400,RW,420,"Accepting transfers ownership to this character and preserves your existing personal room.")
    tx("",RX,BODY+860,RW,"l","muted","The offer lasts 60 seconds.",42)
    line(RX,BODY+1120,RW,220)
    sb("decline",true,"DECLINE") sfill() sb("accept",true,"ACCEPT",true)
end
-- the native panel's notice for the selected room, when nothing else is to be said
local function notice()
    if status then return status end
    if room and sel==room.id then
        if room.role==2 then return {tone="muted",text="Manage settings, invitations and permanent Room Admins."} end
        if room.role==1 then return {tone="muted",text="Shared room. Room Admin permission is permanent for your character."} end
        return {tone="muted",text="Choose Enter to visit this room."}
    end
    return nil
end
local function render()
    if not up then return end
    D,EN={"SCN1","panel|"..W.."|"..H.."|c","title|MY ROOM"},{}
    local sub=S.area~="" and text("Room area: "..S.area,96)
    if sub then add("sub|"..sub) end
    local n=notice()
    local t=n and cut(n.text,96)          -- the host fits the status line to the panel itself
    if t then add("status|"..n.tone.."|"..t) end
    left()
    add("spr|sep|2120|"..TOP.."|10|3400|white|FFFFFF22||d")
    if offer then right_offer() elseif room and sel and room.id==sel then right_room() else right_empty() end
    line(LX,H-320,W-2*LX,240) sfill() sb("host_close",true,"CLOSE")
    up=sf.scene(table.concat(D,"\n")) and true or false
end

-- ---------------------------------------------------------------- server messages
-- every field is checked: a message that does not parse is dropped whole
local function fields(s,n) local f=sf.split(s,"|",n+1) if #f~=n then return nil end return f end
local R={}
-- vw <gen> <avail> <inside> <default> <filter> <page> <pages> <total> <area> {row}
function R.vw(f)
    if uint(f[3],2147483647)~=gv then return false end
    local avail,cur,def=uint(f[4],3),uint(f[5]),uint(f[6])
    local page,pages,total=uint(f[8],99999),uint(f[9],99999),uint(f[10])
    if not avail or not cur or not def or not FILTERW[f[7]] or not page or not pages or not total or page<1 or page>pages then return false end
    local rows={}
    for i=12,#f do
        local x=fields(f[i],8)
        if not x or i>11+ROWS then return false end
        local r={id=uint(x[1]),role=uint(x[2],2),status=uint(x[3],2),online=x[4]=="1",ver=uint(x[5]),inv=x[6]=="1",name=text(x[7],63),owner=text(x[8],60)}
        if not r.id or r.id<1 or not r.role or not r.status or not r.ver or not r.name or not r.owner then return false end
        rows[#rows+1]=r
    end
    S={avail=avail,cur=cur,def=def,filter=f[7],page=page,pages=pages,total=total,area=text(f[11] or "",63) or "",rows=rows}
    -- the selection stays when the room is still listed, else the first row (as the native panel)
    local keepsel=false
    for _,r in ipairs(rows) do if r.id==sel then keepsel=true end end
    if not keepsel and not offer then
        sel=rows[1] and rows[1].id or nil
        local r=rows[1]
        room=r and {id=r.id,role=r.role,status=r.status,ver=r.ver,inside=r.id==cur,build=false,online=r.online,here=true,name=r.name,owner=r.owner,inv={}} or nil
        person,admin,invite,confirm=nil,nil,nil,nil
        if not tab_ok(tab) then tab="room" end
        if sel then
            ask_room()
            if tab=="admins" then members.page=1 ask_members() end
        end
    end
    return true
end
-- rm <gen> <id>|<role>|<status>|<version>|<inside>|<build>|<online>|<here>|<name>|<owner> {i|<char>|<name>}
function R.rm(f)
    if uint(f[3],2147483647)~=gr then return false end
    local x=fields(f[4] or "",10)
    if not x then
        if f[4] and uint(sf.split(f[4],"|",2)[1])==sel then room=nil end   -- gone
        return true
    end
    local r={id=uint(x[1]),role=uint(x[2],2),status=uint(x[3],2),ver=uint(x[4]),inside=x[5]=="1",build=x[6]=="1",online=x[7]=="1",here=x[8]=="1",name=text(x[9],63),owner=text(x[10],60),inv={}}
    if not r.id or r.id~=sel or not r.role or not r.status or not r.ver or not r.name or not r.owner then return false end
    for i=5,#f do
        local v=fields(f[i],3)
        local ch=v and uint(v[2])
        if not v or v[1]~="i" or not ch or not text(v[3],60) then return false end
        r.inv[#r.inv+1]={char=ch,name=text(v[3],60)}
    end
    room=r
    if invite then
        local still=false
        for _,v in ipairs(r.inv) do if v.char==invite then still=true end end
        if not still then invite=nil end
    end
    if not tab_ok(tab) then tab="room" end
    return true
end
-- mb <gen> <room> <page> <pages> <total> {<char>|<name>}
function R.mb(f)
    if uint(f[3],2147483647)~=gm then return false end
    local id,page,pages,total=uint(f[4]),uint(f[5],99999),uint(f[6],99999),uint(f[7])
    if not id or not page or not pages or not total or page<1 or page>pages then return false end
    local rows={}
    for i=8,#f do
        local v=fields(f[i],2)
        local ch=v and uint(v[1])
        if not ch or not text(v[2],60) or #rows>=SROWS then return false end
        rows[#rows+1]={char=ch,name=text(v[2],60)}
    end
    members={room=id,page=page,pages=pages,total=total,rows=rows}
    if admin then
        local still=false
        for _,m in ipairs(rows) do if m.char==admin then still=true end end
        if not still then admin=nil end
    end
    return true
end
-- pp <gen> <page> <pages> {<actor>|<char>|<name>}
function R.pp(f)
    if uint(f[3],2147483647)~=gp then return false end
    local page,pages=uint(f[4],99999),uint(f[5],99999)
    if not page or not pages or page<1 or page>pages then return false end
    local rows={}
    for i=6,#f do
        local v=fields(f[i],3)
        local a,ch=v and handle(v[1]),v and uint(v[2])
        if not a or not ch or not text(v[3],60) or #rows>=SROWS then return false end
        rows[#rows+1]={a=a,char=ch,name=text(v[3],60)}
    end
    people={page=page,pages=pages,rows=rows,asked=true}
    if person then
        local still=false
        for _,p in ipairs(rows) do if p.a==person.a and p.char==person.char then still=true end end
        if not still then person=nil end
    end
    return true
end
-- say <bad|muted> <text>
function R.say(f)
    local t=text(f[4],96)
    if (f[3]~="bad" and f[3]~="muted") or not t then return false end
    status={tone=f[3],text=t}
    return true
end
-- of <room> <token> <name> <from>
function R.of(f)
    local id,tok,name,from=uint(f[3]),uint(f[4]),text(f[5],63),text(f[6],60)
    if not id or not tok or not name or not from then return false end
    offer={room=id,token=tok,name=name,from=from}
    return true
end

-- ---------------------------------------------------------------- clicks
local A={}
for _,f in ipairs(FILTERS) do A["f_"..f]=function() S.filter=f S.page=1 sync() end end
function A.pg_prev() if S.page>1 then S.page=S.page-1 sync() end end
function A.pg_next() if S.page<S.pages then S.page=S.page+1 sync() end end
function A.refresh()
    sync() ask_room()
    if need_people() then ask_people() end
    if tab=="admins" then ask_members() end
end
local function go_tab(t)
    tab=t
    confirm=nil
    if need_people() then ask_people() end
    if t=="admins" then members.page=1 ask_members() end
end
for _,t in ipairs({"room","invites","admins","owner","design"}) do A["t_"..t]=function() if tab_ok(t) then go_tab(t) end end end
function A.rename()
    if not sf.input("name","Room name",room.name,63) then status={tone="bad",text="The text box could not open."} end
end
for s=0,2 do A["st_"..s]=function() act("status",room.id,room.ver,string.lower(STATUSW[s])) end end
function A.enter() act("enter",room.id,room.ver) end
function A.leave() act("leave") end
function A.default() act("default",room.id,room.ver) end
function A.reset()
    if confirm~="reset" then confirm="reset" return end
    confirm=nil
    act("reset",room.id,room.ver)
end
function A.create() act("create") end
local function chosen()
    if not person then status={tone="bad",text="Select an online character first."} return nil end
    return "@"..person.a..":"..person.char
end
function A.invite() local t=chosen() if t then act("invite",room.id,room.ver,t) end end
function A.revoke()
    if not invite then status={tone="bad",text="Select an invitation to revoke first."} return end
    act("revoke",room.id,room.ver,""..invite)
    invite=nil
end
function A.addadmin() local t=chosen() if t then act("admin",room.id,room.ver,t,"add") end end
function A.removeadmin()
    if members.room~=room.id then status={tone="bad",text="Loading this room's members. Please select again when ready."} return end
    if not admin then status={tone="bad",text="Select a room admin to remove first."} return end
    act("admin",room.id,room.ver,""..admin,"remove")
    admin=nil
end
function A.ad_prev()
    if members.total==0 then status={tone="bad",text="This room has no permanent Room Admins."} return end
    if members.page<=1 then status={tone="bad",text="This is the first page of Room Admins."} return end
    members.page=members.page-1 admin=nil ask_members()
end
function A.ad_next()
    if members.total==0 then status={tone="bad",text="This room has no permanent Room Admins."} return end
    if members.page>=members.pages then status={tone="bad",text="This is the last page of Room Admins."} return end
    members.page=members.page+1 admin=nil ask_members()
end
function A.pp_prev() if people.page>1 then people.page=people.page-1 ask_people() end end
function A.pp_next() if people.page<people.pages then people.page=people.page+1 ask_people() end end
function A.pp_refresh() ask_people() end
function A.keep() keep=not keep end
function A.offer() local t=chosen() if t then act("transfer",room.id,room.ver,t,keep and "keep" or "remove") end end
function A.accept() if offer then act("accept",offer.room,nil,""..offer.token) offer=nil sync() end end
function A.decline() offer=nil end
for _,t in ipairs(TOOLS) do
    A["tl_"..t[1]]=function()
        if not sf.tool_open(t[1]) then status={tone="bad",text="That building tool could not open."} end
    end
end

local function open()
    up=true
    confirm=nil
    sync()
    if sel then ask_room() end
    if need_people() then ask_people() end
    if tab=="admins" then ask_members() end
    render()
end

return {
    open=open,
    close=function() up=false req("bye") end,
    action=function(id)
        if type(id)~="string" or not EN[id] then return end
        if id~="reset" then confirm=nil end
        if id~="rename" and id~="keep" and string.sub(id,1,2)~="t_" then status=nil end
        local pre=string.sub(id,1,2)
        local i=uint(string.sub(id,3),99)
        if pre=="r_" and i and S.rows[i] then
            local r=S.rows[i]
            if sel~=r.id then
                sel=r.id
                room={id=r.id,role=r.role,status=r.status,ver=r.ver,inside=r.id==S.cur,build=false,online=r.online,here=true,name=r.name,owner=r.owner,inv={}}
                person,admin,invite=nil,nil,nil
                if not tab_ok(tab) then tab="room" end
                ask_room()
                if tab=="admins" then members.page=1 ask_members() end
            end
        elseif pre=="p_" and i and people.rows[i] then
            local p=people.rows[i]
            person={a=p.a,char=p.char,name=p.name}
        elseif pre=="i_" and i and room and room.inv[i] then
            invite=room.inv[i].char
        elseif pre=="a_" and i and members.rows[i] then
            admin=members.rows[i].char
        elseif A[id] and (room or id=="create" or id=="refresh" or id=="accept" or id=="decline" or string.sub(id,1,2)=="f_" or string.sub(id,1,3)=="pg_") then
            A[id]()
        end
        render()
    end,
    text=function(id,v)
        if id=="name" and room then
            local t=text(v,63)
            if t then act("name",room.id,room.ver,t) else status={tone="bad",text="Enter a name without quotes or command separators."} end
            render()
        end
    end,
    text_cancel=function() end,
    message=function(payload)
        local f=sf.split(payload,"\n",40)
        if f[1]~=MAGIC then return end
        local h=R[f[2]]
        if h and h(f)~=false then render() end
    end,
    -- plugin do my_room <word>: home = enter or create your room, leave = leave it, else open.
    -- A key with nothing to answer it (no My Room on this server) opens the window to say so
    command=function(word)
        local w=string.lower(trim(word or ""))
        if w=="home" or w=="leave" then
            if act(w=="home" and "create" or "leave") then return end
            if up then render() return end
        end
        open()
    end,
}
