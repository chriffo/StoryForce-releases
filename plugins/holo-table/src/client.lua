-- Holo Table client 0.7.0, protocol 4 (FORMAT.md): a full-screen CONSOLE scene (codemp/game/
-- sfp_scene.h, panel|6400|4800|c|console) with the board canvas (ui.board) embedded through the
-- scene's `board` row.
--
-- The server owns boards, members, roles and object ids. This script keeps the last state the
-- server sent (the ink: every object as an opaque canonical ENTRY "<home>~<row>" keyed by id),
-- frames it on the table's chart (sf.board_frame: what the view shows), turns it into a scene,
-- and sends intent. Nothing from the wire reaches a document unchecked: a whole table passes
-- sf.board_ink, every change is re-framed natively (an entry the native refuses resyncs), a
-- re-chart is checked against the server's shown-row count, and every name or title goes
-- through B.clean (the title charset, which is also valid SCN1 text). An invalid scene or
-- board document would FAIL the plugin, so documents are valid by construction and emit()
-- refuses any document over a limit.
--
-- LAYOUT (coordinates are TENTHS of the virtual 640x480 screen; the panel is the whole screen).
-- sf.screen() gives the window's pixel size once per VM (a vid_restart restarts the VM), so the
-- layout is computed in PIXELS and converted: icons are square on screen at every aspect, and the
-- board row is exactly the square the canvas draws (the canvas is physically square).
--   [left rail: one column of icon buttons] [board: the largest square the height allows]
--   [instrument column: zoom, floor steps, the height slider] [right rail: table, people, saving]
-- The board is height-bound on every screen wider than about 4:3 (then the group is centred and
-- the right rail takes up to eight icons of width); at 4:3 and narrower it shrinks to leave the
-- right rail six icons wide. Everything about the view (table name, map, height, span, status)
-- is in the host's title strip.

local LIMIT=B.LIMIT
local INFLIGHT=4                                 -- canvas edits allowed before the server answers
local MAX_SEATED=16
local OFF=131072                                 -- slider values are world z + OFF (never negative)
local SNAP=40                                    -- a height within this of a floor level snaps to it
local ABOVE=64                                   -- a floor level: the slice this far above a floor
local ADV="656::><3669:5556::::::::::559:98=<;:<:9<<58;9>==:=;99<;?:::656:769:8:96::5695>::::676:9>:98595:"
-- id, icon, editors only, hover hint (<= 48 bytes), status hint
local TOOLS={
    {"pan","ic_pan",true,"PAN  drag the map, the wheel zooms","Drag the map to move it. The mouse wheel zooms where you point."},
    {"select","ic_select",true,"SELECT  click to pick, drag to move","Click an object to select it. Drag a marker, arrow or label to move it."},
    {"draw","ic_draw",true,"DRAW  drag to draw freehand","Drag on the board to draw."},
    {"marker","ic_marker",true,"MARKER  click to drop a marker","Click the board to place a marker."},
    {"arrow","ic_arrow",true,"ARROW  drag from start to end","Drag from the start to the end of the arrow."},
    {"label","ic_label",true,"LABEL  type the text, then click","Click the board to place the label. It stays ready until you pick another tool."},
    {"ping","ic_ping",false,"PING  click to flash a point for all","Click the board to ping everyone at this table."},
    {"measure","ic_measure",false,"MEASURE  the distance between two points","Drag between two points to measure the distance."},
    {"erase","ic_erase",true,"ERASE  click an object to remove it","Click an object to erase it."}}
local SWATCH={"FFA85C","6BA3E6","A8FA40","EB6675","BD57F5"}   -- sf_pluginboard.c pb_colours
local CNAME={"Orange","Blue","Green","Red","Violet"}
local ROLE={owner="OWNER",edit="EDITOR",view="VIEWER"}
local NUMBERING={["#"]={"ic_num","Marker text: 1 2 3  (click: A B C)"},["@"]={"ic_abc","Marker text: A B C  (click: none)"},
    [""]={"ic_plain","Marker text: none  (click: 1 2 3)"}}
local CODES={
    created={"holo","Table created. You are the owner."},
    loaded={"holo","Saved table opened. You are the owner."},
    joined={"holo","You joined as a viewer. The owner can let you edit."},
    seated={"notice","You are still at this table. Leave it to join or start another."},
    left={"muted","You left the table."},
    missing={"bad","That table or object is no longer there."},
    table_full={"bad","That table already has eight people."},
    tables_full={"bad","All four tables are in use. Try again soon."},
    seats_full={"bad","All sixteen seats at the holo tables are taken. Try again soon."},
    server_full={"notice","The holo tables are busy (32 people have them open). Press REFRESH to try again."},
    busy={"bad","Leave your table first."},
    rate_limited={"bad","Too many requests at once. Wait a moment."},
    too_large={"bad","That request was too large."},
    invalid={"bad","The server did not accept that request."},
    read_only={"bad","You are a viewer. The owner can let you edit."},
    owner_only={"bad","Only the owner can do that."},
    objects_full={"bad","This table holds 48 objects. Erase something first."},
    not_movable={"bad","Drawings cannot be moved. Erase and redraw instead."},
    stale={"bad","The table changed. Look again, then confirm."},
    saved={"holo","Table saved to your account."},
    occupied={"notice","That slot is in use. Confirm to replace it."},
    save_failed={"bad","Save failed. The saved table was kept."},
    full={"bad","Save failed: your account has no room left. The saved table was kept."},
    changed={"notice","That slot changed since you looked. Look again, then confirm."},
    login={"bad","Saved tables need a StoryForce login."},
    unavailable={"bad","Saved tables cannot be reached right now. Try again soon."},
    empty={"bad","That slot is empty."},
    unreadable={"bad","That slot could not be read. It was left as it is."},
    not_member={"bad","You are not at that table any more."},
    member_gone={"bad","That person has left."},
    unsaved={"notice","Nobody has saved this table since it changed. Leaving ends it and the ink is lost. Leave again to go."},
    undo_empty={"muted","Nothing of yours left to undo."},
    undo_gone={"notice","That edit was changed by someone else and cannot be undone."},
    id_exhausted={"bad","No new tables until the server restarts."},
    dsp_none={"bad","Stand near a display to present."},
    dsp_busy={"bad","That display is showing something else."},
    dsp_denied={"bad","That display is locked or out of reach."}}
-- V events: why the table stopped showing on its display (FORMAT.md *Presenting on a display*)
local DSPWHY={stop="The table is off the display.",gone="The display was removed.",
    taken="A director took over the display.",released="The presenter walked away from the display.",
    left="The presenter left the table. It is off the display.",lost="The display stopped showing this table."}
-- sf.chart_map's refusals, worded
local WHY={loading="is loading",missing="is not installed on this computer",invalid="cannot be charted (its map file is damaged)",
    unsupported="cannot be charted by this game build",denied="cannot be read here",rate="was asked for too often. Wait ten seconds"}

local seq,ack=0,0                 -- last request sent; last request the server answered
local up,offline=false,false      -- scene shown (or minimised); no server session
local screen="lobby"              -- lobby | load (no table) ; table | save | confirm (at a table)
local lobby,lseated               -- {{id,n,owner,map,title}...} or nil before the first list; seats taken
local S                           -- the table: id rev role you title chart cf ents eids erows (all the ink; erows
                                  -- each entry's row, read without splitting it) rows ids hidden
                                  -- (what the view shows) members share open aurebesh dsp dspby
local loading                     -- header + pages being collected
local slots                       -- {4 x "-" | "?" | "!" | title} or nil
local slots_why                   -- the S code that came with them: ok | login | unavailable
local tool,colour="select",1
local label_text                  -- the Label tool's text, once typed (stays armed)
local mtext="#"                   -- marker/arrow text: "#" 1 2 3 (default), "@" A B C, "" none
local selected                    -- object id picked with Select
local canvas_sel                  -- the object the CANVAS last selected (its ring)
local confirm_clear,replace_slot,confirm_leave=false,nil,false
local confirm_off=false           -- CLEAR OFF VIEW armed (a second click erases)
local chart_seq=0                 -- the sequence of the last chart request
local undo_seq=0                  -- the sequence of an UNDO in flight: its delta is worded
local qpan                        -- {dx,dy,span}: a pan waiting for the previous chart answer
local qz                          -- a slice height waiting for the previous chart answer
local measure_a                   -- {x,y}: a viewer's first measuring click
local msel,own_confirm=nil,false  -- the member row the owner picked; MAKE OWNER armed
local undo_n=0                    -- own edits the server stacked, at most 8, since a clear (UNDO enabled)
local ping_note                   -- "Ping: <name>" for the minimised pill until the next open
local flash                       -- {tone,text}: the last answer, until the next action
local notice                      -- a hand-over status kept for the next open (restore or reopen)
local input,serial=nil,0          -- the open text dialog {id,kind}
local resync_at=0                 -- seq of an automatic resync in flight (0 = none)
local viewing=false               -- the canvas is shown
local mymap                       -- the loaded map's chart name (false: unknown), read once
local EN={}                       -- actions enabled in the last document
local MI={}                       -- map -> {t=sf.chart_map table} | {why=reason}: what this computer knows of a map
local FL                          -- {key,z1,z2,floors}: sf.chart_floors of the canvas's region (key without z)
local FLmap                       -- {map,z1,z2}: the last floors range seen on a map (a fallback while scanning)
local pick_map                    -- a map picked with PICK MAP whose bounds are still loading
local settle                      -- region key: a chart made without spawns, to settle on a floor once scanned
local spawn_i={}                  -- map -> the spawn point AT SPAWN showed last
local auto_here=false             -- the table was just created: chart where you stand once it arrives
local SW,SH                       -- the window, pixels (sf.screen, once per VM)
local LY                          -- the table layout for this window (layout())

-- ---------------------------------------------------------------- text
local function width(s,scale)
    local n=0
    for i=1,#s do local b=string.byte(s,i);if b>=32 and b<=126 then n=n+string.byte(ADV,b-31)-48 end end
    return (n*scale+9)//10
end
-- s shortened with "..." to at most maxw tenths at font 2.
local function fit(s,scale,maxw)
    if width(s,scale)<=maxw then return s end
    local dots,n,keep=width("...",scale),0,0
    for i=1,#s do
        n=n+string.byte(ADV,string.byte(s,i)-31)-48
        if (n*scale+9)//10+dots>maxw then break end
        keep=i
    end
    local r=string.sub(s,1,keep)
    while #r>0 and string.byte(r,#r)==32 do r=string.sub(r,1,#r-1) end
    return r.."..."
end
-- At most n bytes (SCN1 field limits count bytes, not width), no trailing space.
local function cut(s,n)
    if #s<=n then return s end
    local r=string.sub(s,1,n)
    while #r>1 and string.byte(r,#r)==32 do r=string.sub(r,1,#r-1) end
    return r
end
local function my_map()
    if mymap==nil then local m=sf.map();mymap=m and B.mapfile(m.path) or false end
    return mymap
end
local function key_of(c) return c.map..","..c.cx..","..c.cy..","..c.span end

-- ---------------------------------------------------------------- state helpers
-- Canvas edits, pings and chart changes do not grey the buttons: only a control request (save,
-- roles, join ...) is waited on, so the rails do not blink on every stroke or height step. A chart
-- change has its own gate (one in flight, chart_busy).
local EDITS={add=true,move=true,del=true,ping=true,undo=true,chart=true}
local ctl=0                       -- seq of the last control request
local function busy() return ctl>ack end
local function editable() return S and (S.role=="owner" or S.role=="edit") end
local function owner() return S and S.role=="owner" end
local function allowed(id)        -- may this player use the tool now
    for _,t in ipairs(TOOLS) do if t[1]==id then
        if t[3] and not editable() then return false end
        if id=="pan" and not (S and S.cf) then return false end
        return true
    end end
    return false
end
local function say(code)
    local c=CODES[code]
    if c then flash={tone=c[1],text=c[2]} end
end
local function request(action,arg,id,rev)
    if seq>=LIMIT then flash={tone="bad",text="Reconnect to keep using the holo table."};return false end
    seq=seq+1
    if not EDITS[action] then ctl=seq end
    if not sf.send("HQ4|"..seq.."|"..id.."|"..rev.."|"..action.."|"..arg) then
        offline=true;ack=seq;return false
    end
    offline=false
    return true
end
local function at(action,arg) return request(action,arg,S.id,S.rev) end
-- placed[seq]: an add or move in flight. Canvas edits carry the revision their gesture STARTED
-- on (rev); the server refuses an add or move made before its last re-chart with "stale",
-- because its board points belong to the old view.
local placed={}
-- counted[seq]: an edit in flight that raised undo_n. Its own delta means the server stacked it;
-- an answer (A) instead means it did not (refused, or a move to where it already was), so the
-- count comes back down and UNDO is not lit for an edit that never happened.
local counted={}
local function count_edit() if undo_n<8 then undo_n=undo_n+1;counted[seq]=true end end   -- the server keeps 8
local function edit(action,arg,rev)
    if seq-ack>=INFLIGHT then flash={tone="bad",text="Waiting for the server to catch up."};return false end
    local ok=request(action,arg,S.id,rev or S.rev)
    if ok and (action=="add" or action=="move") then placed[seq]=true end
    return ok
end
local function resync()
    if resync_at>ack then return end
    if request("sync","",S and S.id or 0,S and S.rev or 0) then resync_at=seq end
end
local function default_tool()
    if not editable() then return "ping" end
    return S.cf and "pan" or "select"
end
local function drop_table()
    S,loading,selected,canvas_sel,confirm_clear,replace_slot,notice=nil,nil,nil,nil,false,nil,nil
    confirm_off=false
    confirm_leave,qpan,qz,measure_a,msel,own_confirm,undo_n,ping_note=false,nil,nil,nil,nil,false,0,nil
    FL,settle,auto_here=nil,nil,false
    if screen~="load" then screen="lobby" end
    tool="select"
end
local function docS() return "HBD2|"..S.title.."|"..S.chart.."|"..table.concat(S.rows,";") end
local function inkS(c,ents) return "HBW1|"..S.title.."|"..(c or S.chart).."|-|"..table.concat(ents or S.ents,";") end
-- What the table shows: the ink framed on chart c (default the table's). On success the shown
-- rows, their ids and the hidden count are set and true is returned; false leaves S as it was
-- (an entry the native refused: the caller resyncs).
local function reframe(c,ents)
    local d,hidden=sf.board_frame(inkS(c,ents))
    local t=d and sf.board_parse(d)
    if not t then return false end
    local ids={}
    for i,row in ipairs(t.rows) do ids[i]=B.rowid(row) end
    S.rows,S.ids,S.hidden=t.rows,ids,hidden
    return true
end
local function chart_busy() return chart_seq>ack end
-- A chart change only moves the view (FORMAT.md *Ink*): nothing is dropped, nothing is asked.
local function chart_request(c)
    if at("chart",c and B.chart_text(c) or "-") then chart_seq=seq end
end

-- ---------------------------------------------------------------- maps
-- What this computer knows of a map (sf.chart_map), asked at most once per map unless it was
-- still loading. nil: not asked yet (and ask=false).
local function map_info(map,ask)
    local m=MI[map]
    if m and (m.t or m.why~="loading") then return m end
    if not ask then return m end
    local t,why=sf.chart_map(map)
    m=t and {t=t} or {why=why or "invalid"}
    if m.why=="denied" or m.why=="rate" then return m end   -- not remembered: a later ask may be allowed
    MI[map]=m
    return m
end
local function median_spawn_z(t)
    local z={}
    for _,s in ipairs(t.spawns) do
        local i=#z+1
        while i>1 and z[i-1]>s.z do z[i]=z[i-1];i=i-1 end
        z[i]=s.z
    end
    if #z==0 then return nil end
    return z[(#z+1)//2]
end
-- The whole map as one chart, from sf.chart_map's bounds. z: the given height, else the median
-- spawn point + 40 (about eye height), else the middle of the map (settled on a floor once the
-- region is scanned).
local function whole_chart(t,z)
    local side=t.x2-t.x1;if t.y2-t.y1>side then side=t.y2-t.y1 end
    side=(side+255)//256*256
    local c={map=t.map,cx=B.clampw((t.x1+t.x2)//2),cy=B.clampw((t.y1+t.y2)//2),z=0,span=B.clamps(side)}
    local m=median_spawn_z(t)
    if z then c.z=B.clampw(z)
    elseif m then c.z=B.clampw(m+40)
    else c.z=B.clampw((t.z1+t.z2)//2);settle=key_of(c) end
    return c
end
local function info_word(map,why) return map.." "..(WHY[why] or "cannot be charted").."." end

-- ---------------------------------------------------------------- the height bar
-- The floors of the canvas's region (sf.chart_floors), fetched when the region changed; while a
-- region is scanning the last range seen on the same map stands in, then the map's bounds.
local fl_miss                     -- the region whose floors were asked for (and missing) in this event
local function floors()
    local c=S and S.cf
    if not c then return nil end
    local k=key_of(c)
    if FL and FL.key==k then return FL end
    if fl_miss==k then return nil end
    fl_miss=k
    local f=sf.chart_floors()
    if f then
        FL={key=k,z1=f.z1,z2=f.z2,floors=f.floors}
        FLmap={map=c.map,z1=f.z1,z2=f.z2}
        return FL
    end
    return nil
end
-- The heights a slice snaps to: each floor + ABOVE, at most 8 spread over the list.
local function levels()
    local f=floors()
    local out={}
    if not f then return out end
    local n=#f.floors
    if n<=8 then
        for i=1,n do out[i]=f.floors[i]+ABOVE end
    else
        for i=0,7 do out[i+1]=f.floors[1+(i*(n-1)+3)//7]+ABOVE end
    end
    return out
end
-- The bar's range in world z: the region's floors, else the map's last floors, else the map's
-- bounds, else 1024 either way; always holding the current height.
local function zrange()
    local c=S.cf
    local lo,hi
    local f=floors()
    if f then lo,hi=f.z1,f.z2+ABOVE
    elseif FLmap and FLmap.map==c.map then lo,hi=FLmap.z1,FLmap.z2+ABOVE
    else
        local m=map_info(c.map,false)
        if m and m.t then lo,hi=m.t.z1,m.t.z2 else lo,hi=c.z-1024,c.z+1024 end
    end
    lo=lo-ABOVE;hi=hi+ABOVE
    if c.z<lo then lo=c.z end
    if c.z>hi then hi=c.z end
    lo=B.clampw(lo);hi=B.clampw(hi)
    if hi-lo<64 then hi=lo+64 end
    return lo,hi
end
local function snap(z)
    for _,l in ipairs(levels()) do if z>=l-SNAP and z<=l+SNAP then return l end end
    return z
end
-- A new slice height: sent now, or (one chart request at a time) when the answer arrives.
local function set_z(z)
    local c=S.cf
    if not c or not editable() then return end
    z=B.clampw(z)
    if chart_busy() then qz=z;return end
    qz=nil
    if z~=c.z then chart_request({map=c.map,cx=c.cx,cy=c.cy,z=z,span=c.span}) end
end
local function floor_step(dir)
    local c=S.cf
    if not c then return end
    local z=qz or c.z
    local best
    for _,l in ipairs(levels()) do
        if dir>0 and l>z+8 and (not best or l<best) then best=l end
        if dir<0 and l<z-8 and (not best or l>best) then best=l end
    end
    set_z(best or (z+dir*128))
end

-- ---------------------------------------------------------------- layout
local function TX(px) return (px*6400+SW//2)//SW end
local function TY(px) return (px*4800+SH//2)//SH end
local function layout()
    if LY then return LY end
    if not SW then
        local w,h=sf.screen()
        if w and h then SW,SH=w,h else SW,SH=1024,768 end
    end
    local ic=SH//22;if ic<26 then ic=26 elseif ic>44 then ic=44 end
    local g=ic//5;if g<4 then g=4 end
    local m=g+2
    local top=130+TY(g+3)
    local bot=4800-TY(m)
    local side=(bot-top)*SH//4800                -- height-bound board, pixels
    local rmin,rmax=ic*6,ic*8
    local fixed=2*m+2*ic+3*g
    local bh=bot-top
    if fixed+side+rmin>SW then side=SW-fixed-rmin;bh=TY(side) end
    local r=SW-fixed-side;if r>rmax then r=rmax end
    local off=(SW-fixed-side-r)//2
    local lx=off+m
    local bx=lx+ic+g
    local ix=bx+side+g
    local rx=ix+ic+g
    LY={iw=TX(ic),ih=TY(ic),gy=TY(2),g=TX(g),gyy=TY(g),
        LX=TX(lx),BX=TX(bx),BY=top,BW=TX(bx+side)-TX(bx),BH=bh,IX=TX(ix),RX=TX(rx),RW=TX(rx+r)-TX(rx),
        TOP=top,BOT=top+bh}
    return LY
end

-- ---------------------------------------------------------------- document building
local D,NE,NL,NS,NP,NR,NW,H,W={},0,0,0,0,0,0,0,0   -- NW: list rows
local function add(s) D[#D+1]=s end
local function begin(w,h,sub)
    D={"SCN1","panel|"..w.."|"..h.."|c|console","title|HOLO TABLE"};EN={};NE,NL,NS,NP,NR,H,W=0,0,0,0,0,h,w;NW=0
    if sub and sub~="" then add("sub|"..cut(sub,96)) end
end
local function spr(x,y,w,h,art,tone,act,fl)
    if act~="" and fl~="d" and fl~="hd" then EN[act]=true end
    NE=NE+1;add("spr||"..x.."|"..y.."|"..w.."|"..h.."|"..art.."|"..tone.."|"..act.."|"..fl)
end
local function txt(x,y,w,al,sc,tone,s)
    if not s or s=="" then return end
    NE=NE+1;add("txt||"..x.."|"..y.."|"..w.."|"..al.."|2|"..sc.."|"..tone.."|"..s)
end
local function para(x,y,w,h,sc,tone,s)
    if not s or s=="" or h<60 then return end
    NP=NP+1;add("para||"..x.."|"..y.."|"..w.."|"..h.."|l|2|"..sc.."|"..tone.."|"..cut(s,480))
end
-- An icon button. state: n normal, a active (latched, warm), d disabled. hint <= 48 bytes.
local function ico(x,y,w,h,art,tone,act,state,hint)
    if act~="" and state~="d" then EN[act]=true end
    NE=NE+1;add("ico||"..x.."|"..y.."|"..w.."|"..h.."|"..art.."|"..tone.."|"..act.."|"..state.."|"..cut(hint or "",48))
end
local function rule(x,y,len,o,tone) NE=NE+1;add("rule|"..x.."|"..y.."|"..len.."|"..o.."|"..(tone or "66E6FF33")) end
local function head(x,y,w,s,right)   -- a section heading: small holo caps over a hairline
    txt(x,y,w,"l",38,"holo",s)
    if right then txt(x,y,w,"r",38,"muted",right) end
    rule(x,y+125,w,"h","66E6FF40")
end
local function line(x,y,w,h) NL=NL+1;add("line|"..x.."|"..y.."|"..w.."|"..h) end
local function st(sc,tone,s) NS=NS+1;add("seg|t|2|"..sc.."|"..tone.."|"..s) end
local function sfill() NS=NS+1;add("seg|f|00000000") end
local function gap(w) NS=NS+1;add("seg|g|"..w) end
local function sb(act,style,on,label)
    if on then EN[act]=true end
    NS=NS+1;add("seg|b|"..act.."|"..style.."|"..(on and "1" or "0").."|"..label)
end
local function tog(act,on,en,label)
    if en then EN[act]=true end
    NS=NS+1;add("seg|o|"..act.."|"..(on and "1" or "0").."|"..(en and "1" or "0").."|"..label)
end
local function slider(x,y,w,h,act,v,mn,mx,stp,en,ticks,fl,bias)
    if en then EN[act]=true end
    NR=NR+1
    add("slider||"..x.."|"..y.."|"..w.."|"..h.."|v|"..act.."|"..v.."|"..mn.."|"..mx.."|"..stp.."|"..(en and "1" or "0").."|"..ticks.."|"..fl.."|"..bias)
end
-- The status: the last answer wins over the given state line.
local function status(tone,text)
    if flash then tone,text=flash.tone,flash.text end
    if text and text~="" then add("status|"..tone.."|"..cut(text,96)) end
end
local function emit()
    local doc=table.concat(D,"\n")
    if #doc>16384 or NE>256 or NL>32 or NS>192 or NP>8 or NR>8 or NW>256 then
        EN={host_close=true}
        doc="SCN1\npanel|3000|1200|c|console\ntitle|HOLO TABLE\nstatus|bad|This table cannot be shown. Close and reopen it."
    end
    return doc
end

-- ---------------------------------------------------------------- the lobby and saved tables
local function offline_doc()
    begin(3200,1500,"Offline")
    txt(200,420,2800,"l",60,"text","The holo tables are not available here.")
    txt(200,600,2800,"l",46,"field","This server does not run Holo Table, or it is still connecting.")
    status("bad","No connection to the holo tables.")
    line(200,1150,2800,220);sfill();sb("retry","p",true,"TRY AGAIN")
    return emit()
end

-- The lowest "Table N" no table here is called.
local function default_name()
    for n=1,99 do
        local name="Table "..n
        local used=false
        for _,t in ipairs(lobby or {}) do if t.title==name then used=true end end
        if not used then return name end
    end
    return "Table"
end
local function lobby_doc()
    local n=lobby and #lobby or 0
    local seats=lseated and lseated>=MAX_SEATED
    local full=lobby and n>=4
    local top=n>0 and 460+n*420 or 720             -- where START goes: under the rows
    local H=top+1000
    begin(3600,H,"Lobby")
    local X,WW=200,3200
    head(X,260,WW,"TABLES ON THIS SERVER",lobby and (n.."/4 TABLES  "..(lseated or 0).."/16 SEATS") or "CHECKING")
    if n==0 then txt(X,470,WW,"l",50,"muted",lobby and "No tables yet. Start one: you can rename it later." or "Looking for tables.") end
    local here=my_map()
    for i=1,n do
        local t,y=lobby[i],460+(i-1)*420
        spr(X,y,WW,380,"white","66E6FF0D","","")
        rule(X,y,380,"v","66E6FF80")
        txt(X+90,y+50,2300,"l",60,"text",fit(t.title,60,2300))
        local about=t.n.."/8 at the table  -  run by "..t.owner
        if t.map~="-" then about=about.."  -  "..t.map end
        txt(X+90,y+210,2300,"l",42,"muted",fit(about,42,2300))
        if here and t.map~="-" and t.map~=here then txt(X+90,y+300,2300,"l",36,"notice","Charted on another map than yours") end
        line(X+2450,y+80,680,220);sfill()
        if t.n<8 then sb("join_"..t.id,"p",not busy() and not seats,"JOIN") else sb("full_"..t.id,"m",false,"FULL") end
    end
    local y=top
    head(X,y,WW,"START")
    ico(X,y+200,300,300,"ic_new","holo","new",(busy() or full or seats) and "d" or "n","New table: you own it, rename it later")
    txt(X+360,y+230,1100,"l",50,"text","NEW TABLE")
    txt(X+360,y+360,1100,"l",36,"muted","Charted where you stand")
    ico(X+1650,y+200,300,300,"ic_load","holo","load",(busy() or full or seats) and "d" or "n","Open a table saved in your account")
    txt(X+2010,y+230,1100,"l",50,"text","LOAD SAVED")
    txt(X+2010,y+360,1100,"l",36,"muted","From your account")
    if full then txt(X,y+560,WW,"l",40,"notice","All four tables are in use, so no new or saved table can open now.")
    elseif seats then txt(X,y+560,WW,"l",40,"notice","All sixteen seats are taken. A table opens again when someone leaves.") end
    status("muted",busy() and "Waiting for the server." or (n>0 and "Join a table or start one." or "Start a table."))
    line(X,H-220,WW,180);sfill();sb("refresh","m",true,"REFRESH")
    return emit()
end

local function slot_word(v)
    if v=="-" then return "Empty" elseif v=="?" then return "Unavailable" elseif v=="!" then return "Unreadable" end
    return v
end

local function load_doc()
    begin(3600,2800,"Saved tables")
    local X,WW=200,3200
    head(X,260,WW,"YOUR SAVED TABLES")
    for i=1,4 do
        local v,y=slots and slots[i],460+(i-1)*400
        spr(X,y,WW,350,"white","66E6FF0D","","")
        txt(X+90,y+40,600,"l",36,"muted","SLOT "..i)
        txt(X+90,y+160,2200,"l",56,v and v~="-" and v~="?" and v~="!" and "text" or "muted",v and fit(slot_word(v),56,2200) or "Checking")
        line(X+2450,y+70,680,220);sfill()
        sb("lslot_"..i,"p",not busy() and v~=nil and v~="-" and v~="?" and v~="!","LOAD")
    end
    if slots and slots_why=="login" then
        txt(X,2100,WW,"l",42,"notice","Log in to a StoryForce account to use saved tables.")
    elseif slots and slots_why=="unavailable" then
        txt(X,2100,WW,"l",42,"notice","Saved tables cannot be reached right now. Try again soon.")
    end
    status("muted","A saved table opens as a new table with you as the owner.")
    line(X,2560,WW,180);sb("back","m",true,"BACK");sfill()
    return emit()
end

-- ---------------------------------------------------------------- the table
local function tool_hint()
    if loading then return "muted","Receiving the table." end
    if busy() then return "muted","Waiting for the server." end
    if S.cf then
        local here=my_map()
        if here and S.cf.map~=here then
            local m=MI[S.cf.map]
            if m and m.why and m.why~="loading" then return "bad",info_word(S.cf.map,m.why).." You see the grid only." end
        end
    end
    if tool=="label" and not label_text then return "muted","Click LABEL to type the label first." end
    if tool=="measure" and not editable() then
        return "muted",measure_a and "Now click the end point." or "Click two points to measure the distance between them."
    end
    if not editable() then
        if tool=="ping" then return "muted","Click the board to ping everyone at this table." end
        return "muted","You are a viewer. Ping and measure; the owner can let you edit."
    end
    if not S.cf then return "muted","No map yet: chart where you stand, the whole map, or another map (left)." end
    for _,t in ipairs(TOOLS) do if t[1]==tool then
        local h=t[5]
        if tool=="label" and label_text then h="Click to place '"..label_text.."'. It stays ready." end
        if tool=="marker" or tool=="arrow" then
            h=h..(mtext=="#" and " Numbered 1 2 3." or (mtext=="@" and " Lettered A B C." or ""))
        end
        return "muted",h
    end end
    return "muted",""
end
local function member_by_num(n)
    for _,m in ipairs(S.members) do if m.num==n then return m end end
    return nil
end

-- The left rail: one column of icon buttons (tools, numbering, colours, undo; the map controls
-- at the foot). A viewer gets only the tools a viewer can use.
local function left_rail(L)
    local x,w,h,y=L.LX,L.iw,L.ih,L.TOP
    local ed=editable()
    for _,t in ipairs(TOOLS) do
        if ed or not t[3] then
            local on=allowed(t[1])
            local hint=t[4]
            if t[1]=="label" and label_text then hint="LABEL  '"..label_text.."' (click to retype)" end
            ico(x,y,w,h,t[2],on and "text" or "muted","tool_"..t[1],(not on) and "d" or (tool==t[1] and "a" or "n"),hint)
            y=y+h+L.gy
        end
    end
    if not ed then return end
    y=y+L.gyy
    rule(x,y-L.gyy//2,w,"h")
    local nm=NUMBERING[mtext]
    ico(x,y,w,h,nm[1],"field","mtext","n",nm[2]);y=y+h+L.gy
    local ch=(h*5)//8
    for i=1,5 do
        ico(x,y,w,ch,"white",SWATCH[i],"col_"..i,i==colour and "a" or "n",CNAME[i].." ink");y=y+ch+L.gy
    end
    y=y+L.gyy
    rule(x,y-L.gyy//2,w,"h")
    ico(x,y,w,h,"ic_undo","text","undo",undo_n>0 and "n" or "d","Undo your last edit");y=y+h+L.gy
    -- the map controls, from the foot up
    local yb=L.BOT-h
    local chart=true
    local cm=S.cf and S.cf.map or my_map()
    local m=cm and map_info(cm,not MI[cm])
    local sp=m and m.t and m.t.spawns or {}
    local si=cm and spawn_i[cm] or 0
    local nexti=#sp>0 and (si%#sp)+1 or 0
    ico(x,yb,w,h,"ic_spawn","text","chart_spawn",(chart and #sp>0) and "n" or "d",
        #sp>0 and ("At spawn point "..nexti.." of "..#sp) or "At a spawn point (none known yet)");yb=yb-h-L.gy
    ico(x,yb,w,h,"ic_whole","text","chart_whole",chart and "n" or "d","The whole map");yb=yb-h-L.gy
    ico(x,yb,w,h,"ic_here","text","chart_here",chart and "n" or "d","Chart where you stand");yb=yb-h-L.gy
    ico(x,yb,w,h,"ic_map","holo","pick",chart and "n" or "d","Chart another map");yb=yb-h-L.gy
    if yb+h>y then rule(x,yb+h+L.gy-L.gyy//2,w,"h") end
end

-- The instrument column beside the board: zoom, the floor steps and the height bar.
local function instruments(L)
    local x,w,h=L.IX,L.iw,L.ih
    local c=S.cf
    local ed=editable() and c~=nil
    local zed=ed
    local y=L.TOP
    ico(x,y,w,h,"ic_zin","text","zoom_in",(ed and c.span>B.SPAN_MIN) and "n" or "d","Zoom in");y=y+h+L.gy
    ico(x,y,w,h,"ic_zout","text","zoom_out",(ed and c.span<B.SPAN_MAX) and "n" or "d","Zoom out");y=y+h+L.gy
    y=y+L.gyy
    rule(x,y-L.gyy//2,w,"h")
    ico(x,y,w,h,"ic_up","text","floor_up",zed and "n" or "d","Up a floor");y=y+h+L.gy
    local yb=L.BOT-h
    ico(x,yb,w,h,"ic_down","text","floor_down",zed and "n" or "d","Down a floor")
    local sh=yb-L.gy-y
    if c and sh>=300 then
        local lo,hi=zrange()
        local ticks={}
        for _,l in ipairs(levels()) do if l>=lo and l<=hi then ticks[#ticks+1]=tostring(l+OFF) end end
        local z=qz or c.z
        if z<lo then z=lo elseif z>hi then z=hi end
        slider(x,y,w,sh,"z",z+OFF,lo+OFF,hi+OFF,1,editable(),table.concat(ticks,","),"lv",OFF)
    elseif sh>=60 then
        rule(x+w//2,y,sh,"v","66E6FF26")
    end
end

-- ON THE TABLE: one row per object, in board order, in its colour. A click flashes it on your
-- own board (local only); an editor's ERASE removes it (strokes are hard to hit otherwise).
local KIND={t="MARKER",a="ARROW",l="LABEL",s="DRAWING"}
-- A stroke row is split into 4 fields only: its points stay one field that is never walked
-- (B.split stops at the third comma), which keeps a 48-stroke board cheap.
local function obj_row(row)
    local ty=B.rowtype(row)
    if ty=="s" then return ty,B.uint(B.split(row,44,4)[3] or "",5) or 1,"" end
    local f=B.split(row,44,8)
    return ty,B.uint(f[7] or "",5) or 1,f[8] or ""
end
-- The board point of object i (a stroke: its first point), or nil.
local function obj_point(i)
    local row=S.rows[i]
    if not row then return nil end
    local f=B.split(row,44,B.rowtype(row)=="s" and 4 or 8)
    if B.rowtype(row)=="s" then
        local p=f[4] or ""
        if #p<4 then return nil end
        local function d(k) local c=string.byte(p,k);return c<58 and c-48 or c-87 end
        local x,y=d(1)*32+d(2),d(3)*32+d(4)
        if x>1000 or y>1000 then return nil end
        return x,y
    end
    return B.uint(f[3] or "",1000),B.uint(f[4] or "",1000)
end
local function legend(X,y,WW,h)
    if h<520 then return end
    head(X,y,WW,"ON THE TABLE",#S.ents.."/48")
    y=y+170;h=h-170
    -- ink off the view is kept (FORMAT.md *Ink*): say how much, so CLEAR and the 48 are honest
    -- and the owner can erase just those (CLEAR OFF VIEW, a second click confirms)
    if S.hidden>0 then
        txt(X,y+10,WW,"l",36,"muted",fit(S.hidden.." more off this view, kept",36,WW))
        y=y+140;h=h-140
        if owner() then
            line(X,y,WW,170);sfill();sb("clearoff","m",not busy(),confirm_off and "CONFIRM" or "CLEAR OFF VIEW")
            y=y+200;h=h-200
        end
    end
    if #S.rows==0 then txt(X,y+20,WW,"l",38,"muted",S.hidden>0 and "Nothing in this view." or "Nothing yet.");return end
    local rh=170
    EN.objs=true
    add("list|objs|"..X.."|"..y.."|"..WW.."|"..(h//rh*rh).."|"..rh.."|0|0|"..(S.rev%999999999))
    local ed=editable()
    if ed then EN.odel=true end
    for i,row in ipairs(S.rows) do
        local ty,col,lab=obj_row(row)
        local t=KIND[ty] or "OBJECT"
        if lab~="" then t=t.."  "..lab end
        NW=NW+1
        add("row|"..(SWATCH[col] or SWATCH[1]).."|"..cut(t,96).."||"..(ed and "odel|X" or "|").."||")
    end
end

-- The right rail: the table, its people, sharing and saving.
local function right_rail(L)
    local X,WW=L.RX,L.RW
    local mine=owner()
    local y=L.TOP
    txt(X,y,WW,"l",56,"text",fit(S.dtitle,56,WW))
    txt(X,y+190,WW,"l",38,"muted",fit(ROLE[S.role].."  -  "..#S.ents.."/48 objects",38,WW))
    y=y+380
    head(X,y,WW,"PEOPLE",#S.members.."/8")
    y=y+190
    local rh=200
    for _,m in ipairs(S.members) do
        local act=(mine and m.role~="owner") and ("msel_"..m.num) or ""
        local picked=msel==m.num
        spr(X,y,WW,rh-20,"white",picked and "66E6FF33" or (m.num==S.you and "66E6FF14" or "66E6FF08"),act,act=="" and "" or (busy() and "d" or "h"))
        spr(X,y,20,rh-20,"white",SWATCH[m.col] or SWATCH[1],"","")
        local role=ROLE[m.role]
        local rw=width(role,34)
        local nx=X+70
        local room=WW-(nx-X)-rw-50
        if m.share then ico(nx,y+(rh-20-140)//2,100,140,"ic_share","notice","","n","Sharing position");nx=nx+120;room=room-120 end
        txt(nx,y+40,room,"l",46,m.num==S.you and "holo" or "text",fit(m.name,46,room))
        txt(X,y+60,WW-30,"r",34,m.role=="owner" and "accent" or "muted",role)
        y=y+rh
    end
    local pick=mine and msel and member_by_num(msel)
    if pick then
        line(X,y,WW,200)
        sb("mrole","p",not busy(),pick.role=="view" and "LET EDIT" or "VIEW ONLY");sfill()
        sb("mown","p",not busy(),own_confirm and "CONFIRM" or "MAKE OWNER")
        y=y+230
    end
    y=y+40
    line(X,y,WW,200);tog("share",S.share,not busy(),"SHARE MY POSITION");y=y+220
    if mine then line(X,y,WW,200);tog("open",S.open,not busy(),"EVERYONE EDITS");y=y+220
    elseif S.open then txt(X,y+30,WW,"l",38,"muted","Everyone here may edit.");y=y+180 end
    -- a table setting (owner): the table's text (labels, marker and arrow text) in Aurebesh for
    -- everyone at it; everyone else sees its state
    line(X,y,WW,200);tog("aurebesh",S.aurebesh,mine and not busy(),"AUREBESH LABELS");y=y+220
    -- the display this table is presented on (a world screen everyone in the room sees)
    if S.dsp>0 then
        txt(X,y+30,WW,"l",38,"holo",fit("On screen: display "..S.dsp..(S.dspby~="" and ("  -  "..S.dspby) or ""),38,WW));y=y+180
    end
    -- the foot: the actions on the table, then (above them) what needs an answer
    local ih=L.ih
    local yb=L.BOT-ih
    local n=5
    local step=(WW-L.iw)//(n-1)
    ico(X,yb,L.iw,ih,"ic_save","text","save",busy() and "d" or (screen=="save" and "a" or "n"),"Save to your account")
    ico(X+step,yb,L.iw,ih,"ic_rename","text","rename",(mine and not busy()) and "n" or "d",mine and "Rename the table" or "Rename (owner)")
    ico(X+2*step,yb,L.iw,ih,"ic_present","text","present",(editable() and not busy()) and (S.dsp>0 and "a" or "n") or "d",
        S.dsp>0 and "STOP showing on display "..S.dsp or (editable() and "PRESENT on the display you stand by" or "Present (owner or editor)"))
    ico(X+3*step,yb,L.iw,ih,"ic_clear","text","clear",(mine and not busy() and #S.ents>0) and (confirm_clear and "a" or "n") or "d",
        confirm_clear and "Click again to erase every object" or "Clear all ink (owner)")
    ico(X+4*step,yb,L.iw,ih,"ic_leave","text","leave",busy() and "d" or (confirm_leave and "a" or "n"),
        confirm_leave and "Click again: the table and its ink end" or "Leave the table")
    yb=yb-L.gyy
    rule(X,yb,WW,"h")
    if screen=="save" or screen=="confirm" then
        local bh=screen=="save" and 6*220+190 or 900
        local sy=yb-40-bh
        if sy<y then sy=y end
        if screen=="save" then
            head(X,sy,WW,"SAVE TO SLOT");sy=sy+190
            for i=1,4 do
                local v=slots and slots[i]
                line(X,sy,WW,200)
                st(40,"muted",tostring(i));gap(30)
                st(40,v and v~="-" and "text" or "muted",fit(v and slot_word(v) or "Checking",40,WW-700))
                sfill()
                if v=="-" then sb("sslot_"..i,"p",not busy(),"SAVE")
                else sb("sslot_"..i,"m",not busy() and v~=nil and v~="?","REPLACE") end
                sy=sy+220
            end
            line(X,sy,WW,200);sfill();sb("tablev","m",true,"BACK")
        else
            head(X,sy,WW,"REPLACE SAVED TABLE");sy=sy+190
            para(X,sy,WW,400,42,"text","Replace '"..slot_word(slots and slots[replace_slot] or "?").."' in slot "..replace_slot.."?")
            sy=sy+420
            line(X,sy,WW,200);sb("replace","p",not busy(),"REPLACE");sfill();sb("tablev","m",true,"KEEP")
        end
        return
    end
    local tone,text=tool_hint()
    para(X,y+20,WW,300,38,tone=="bad" and "bad" or "muted",text)
    legend(X,y+360,WW,yb-40-(y+360))
end

local function table_doc()
    local L=layout()
    local sub=S.dtitle
    if S.cf then
        sub=sub.."  /  "..S.cf.map
        local here=my_map()
        if here and here~=S.cf.map then sub=sub.." (not your map)" end
        sub=sub.."  /  Z "..S.cf.z.."  /  "..S.cf.span.." U"
    else sub=sub.."  /  no map" end
    begin(6400,4800,sub)
    add("board|"..L.BX.."|"..L.BY.."|"..L.BW.."|"..L.BH)
    left_rail(L)
    instruments(L)
    right_rail(L)
    -- the strip carries answers and alerts; the tool's help is the rail's paragraph
    local tone,text=tool_hint()
    if flash or tone~="muted" then status(tone,text) end
    add("mini|accent|1|HOLO")
    add("mini|text|0|"..cut(S.dtitle,24))
    if ping_note then add("mini|notice|0|"..cut(ping_note,24)) else add("mini|muted|0|"..#S.members.." at the table") end
    return emit()
end

-- The canvas is only re-sent when what it shows changed: content (revision), edit right, tool
-- or colour. Roster changes and ordinary refreshes never touch it. sf.board_view cannot clear
-- the canvas's own selection ring, and the ring drops only when its object leaves the document,
-- so on a tool change the view is sent once WITHOUT the selected row, then whole, in the same
-- event (nothing is drawn in between).
local last_view,last_tool
local function canvas_tool()
    local ed=editable()
    if tool=="draw" then return ed and "draw" or ""
    elseif tool=="arrow" then return ed and "line" or ""
    elseif tool=="pan" then return ed and "pan" or ""
    elseif tool=="measure" then return ed and "line" or "point"
    elseif tool=="ping" or tool=="marker" or tool=="label" then return "point" end
    return ""
end
local function show_board()
    if not up or not S or loading then
        if viewing then viewing,last_view=false,nil;sf.board_view() end
        return
    end
    local ed=editable()
    local ctool=canvas_tool()
    local reset=canvas_sel~=nil and last_tool~=nil and last_tool~=tool
    local labels=S.aurebesh and "aurebesh" or nil
    local key=S.id..":"..S.rev..":"..(ed and 1 or 0)..":"..ctool..":"..colour..":"..(labels or "")
    if viewing and key==last_view and not reset then last_tool=tool;return end
    local doc=docS()
    if not sf.board_parse(doc) then flash={tone="bad",text="The table data was invalid. Refreshing."};resync();return end
    if reset and viewing then
        local rows={}
        for i,id in ipairs(S.ids) do if id~=canvas_sel then rows[#rows+1]=S.rows[i] end end
        sf.board_view(S.id,S.rev,"HBD2|"..S.title.."|"..S.chart.."|"..table.concat(rows,";"),ed and true or false,ctool,colour,labels)
    end
    if reset then canvas_sel=nil end
    viewing=sf.board_view(S.id,S.rev,doc,ed and true or false,ctool,colour,labels) and true or false
    last_view=viewing and key or nil
    last_tool=tool
    -- a chart of a map this client is not on: ask once whether it is installed here (the canvas
    -- shows it now, so the host allows the question)
    if viewing and S.cf and S.cf.map~=my_map() and not MI[S.cf.map] then map_info(S.cf.map,true) end
end
local function render()
    if not up then return end
    fl_miss=nil
    local doc
    if offline then doc=offline_doc()
    elseif S then doc=table_doc()
    elseif screen=="load" then doc=load_doc()
    else doc=lobby_doc() end
    if not S and viewing then viewing,last_view=false,nil;sf.board_view() end
    if not sf.scene(doc) then up=false end
    -- a chart to settle whose region is already scanned (the same map picked again): only its
    -- height changed, so no chart_ready comes; settle from the floors known now
    if settle and S and S.cf and settle==key_of(S.cf) then
        local f=floors()
        if f then
            settle=nil
            if #f.floors>0 and editable() then set_z(f.floors[#f.floors]+ABOVE) end
        end
    end
end

-- ---------------------------------------------------------------- the wire
local NF={L=6,B=12,P=7,R=8,D=7,G=7,M=5,S=8,A=4,V=7}
local function parse_lobby(s)
    if #s>640 then return nil end
    local out={}
    if s=="" then return out end
    local rows=B.split(s,59,5)
    if #rows>4 then return nil end
    for i,r in ipairs(rows) do
        local f=B.split(r,44,5)
        local id,n=B.uint(f[1],LIMIT),B.uint(f[2] or "",8)
        if #f~=5 or not id or not n or not B.title(f[3],20) or (f[4]~="-" and not B.map(f[4])) or not B.title(f[5],32) then return nil end
        out[i]={id=id,n=n,owner=B.clean(f[3],20,"Player"),map=f[4],title=B.clean(f[5],32,"Untitled")}
    end
    return out
end
local function parse_members(s)
    if #s>480 then return nil end
    local rows=B.split(s,59,9)
    if #rows>8 then return nil end
    local out={}
    for i,r in ipairs(rows) do
        local f=B.split(r,44,5)
        local num,col=B.uint(f[1],LIMIT),B.uint(f[4] or "",5)
        if #f~=5 or not num or not ROLE[f[2]] or (f[3]~="0" and f[3]~="1") or not col or col<1 or not B.title(f[5],20) then return nil end
        out[i]={num=num,role=f[2],share=f[3]=="1",col=col,name=B.clean(f[5],20,"Player")}
    end
    return out
end
local function set_role(role)
    local was=editable()
    S.role=role
    if not allowed(tool) then tool=default_tool() end
    if role=="view" then
        selected,confirm_clear,qpan,qz=nil,false,nil,nil
        if screen=="confirm" then screen="table" end
    end
    if role~="owner" then confirm_clear,confirm_off,msel,own_confirm=false,false,nil,false end
    if was~=editable() then measure_a=nil end
end
-- Chart where the local player stands: a 2048 square around them, sliced just above the head.
-- With no position (spectating, following, dead), the whole loaded map instead.
local function chart_here(button)
    local h=sf.chart_here()
    if not h or not h.map then
        if button then flash={tone="bad",text="No map data here. Try again in a moment."} end
        return
    end
    if not h.x then
        local m=map_info(h.map,true)
        if m and m.t then chart_request(whole_chart(m.t))
        elseif button then flash={tone="bad",text="Your position is not available while spectating or dead. Stand in the map and try again."} end
        return
    end
    chart_request({map=h.map,cx=h.x,cy=h.y,z=B.clampw(h.z+40),span=2048})
end
-- The header and every page arrived: validate the whole table's ink once, natively, and frame it.
local function finish()
    local L=loading;loading=nil
    local ink="HBW1|"..L.title.."|"..L.chart.."|-|"..table.concat(L.parts,";")
    local t=#ink<=B.INK and sf.board_ink(ink)
    local same=S and S.id==L.id
    local was,ok=S,false
    if t and #t.entries==L.count and t.chart==L.chart then
        S={id=L.id,rev=L.rev,role=L.role,you=L.you,title=L.title,dtitle=B.clean(L.title,32,"Untitled"),
            chart=t.chart,cf=B.chart(t.chart),ents=t.entries,eids=t.ids,erows=t.rows,rows={},ids={},hidden=0,
            members=same and was.members or {},share=same and was.share or false,open=same and was.open or false,
            aurebesh=same and was.aurebesh or false,
            dsp=same and was.dsp or 0,dspby=same and was.dspby or ""}
        ok=reframe()
    end
    if not ok then
        S=was
        flash={tone="bad",text="The table arrived damaged. Press REFRESH to try again."}
        return
    end
    if not same then
        selected,canvas_sel,notice,confirm_leave,qpan,qz,measure_a,msel,own_confirm,undo_n=nil,nil,nil,false,nil,nil,nil,nil,false,0
        FL=nil
        tool=default_tool()
    end
    set_role(L.role)
    if screen=="lobby" or screen=="load" then screen="table" end
    if L.code=="joined" and L.role=="edit" then flash={tone="holo",text="You joined. Everyone at this table may edit."}
    elseif L.code~="sync" then say(L.code) end
    -- a new table charts where its owner stands at once (one less click)
    auto_here=L.code=="created" and not S.cf and editable()
    resync_at=0
end
-- One content delta. The entries change, then the shown rows are re-framed natively (which
-- also validates every entry); false = a delta that did not fit our copy (the caller resyncs).
local function apply(op,arg)
    if op=="set" then
        -- a whole entry "<home>~<row>": added, or replacing the same id (a move, an undo)
        if #arg>258 then return false end
        local home,row=B.entry(arg)
        local id=row and B.rowid(row)
        if not id or (home~="-" and not B.chart(home)) then return false end
        local ents,eids,erows,k={},{},{},nil
        for i,v in ipairs(S.eids) do ents[i]=S.ents[i];eids[i]=v;erows[i]=S.erows[i];if v==id then k=i end end
        if not k then
            if #ents>=B.OBJECTS then return false end
            k=#ents+1;eids[k]=id
        end
        ents[k]=arg;erows[k]=row
        if not reframe(nil,ents) then return false end
        S.ents,S.eids,S.erows=ents,eids,erows
        -- an object an undo or another member's move took out of view is no longer picked
        local shown=false
        for _,v in ipairs(S.ids) do if v==id then shown=true end end
        if not shown then
            if selected==id then selected=nil end
            if canvas_sel==id then canvas_sel=nil end
        end
    elseif op=="del" then
        local id=B.uint(arg,1000000)
        local ents,eids,erows,found={},{},{},false
        for i,v in ipairs(S.eids) do
            if v==id then found=true else ents[#ents+1]=S.ents[i];eids[#eids+1]=v;erows[#erows+1]=S.erows[i] end
        end
        if not found or not reframe(nil,ents) then return false end
        S.ents,S.eids,S.erows=ents,eids,erows
        if selected==id then selected=nil end
        if canvas_sel==id then canvas_sel=nil end
    elseif op=="title" then
        if not B.title(arg,32) then return false end
        S.title,S.dtitle=arg,B.clean(arg,32,"Untitled")
    elseif op=="rechart" then
        -- the same native frame the server ran, on the same entries; the count proves it matched
        local f=B.split(arg,44,2)
        local count,c=B.uint(f[1],B.OBJECTS),f[2]
        if not count or not c or #c>96 then return false end
        local ents=B.rehome(S.ents,S.chart,c)
        local was=S.cf
        local keep_rows,keep_ids,keep_hidden=S.rows,S.ids,S.hidden
        if not reframe(c,ents) or #S.rows~=count then S.rows,S.ids,S.hidden=keep_rows,keep_ids,keep_hidden;return false end
        local cf=B.chart(c)
        -- a height-only change moves nothing: undo and a measuring start stay valid
        local zonly=was and cf and was.map==cf.map and was.cx==cf.cx and was.cy==cf.cy and was.span==cf.span
        S.ents,S.chart,S.cf=ents,c,cf
        local ids=S.ids
        local keep,ring=false,false
        for _,v in ipairs(ids) do if v==selected then keep=true end;if v==canvas_sel then ring=true end end
        if not keep then selected=nil end
        if not ring then canvas_sel=nil end
        if not zonly then measure_a=nil end   -- undo stays: it acts on the ink, wherever it is
        -- moved to a map this client is not on: the last answer is about the old view; let the
        -- new map's state (not installed) speak on the strip
        if cf and (not was or was.map~=cf.map) and cf.map~=my_map() and flash and flash.tone~="bad" then flash=nil end
        if not S.cf and tool=="pan" then tool="select" end
        -- the first chart of a table: PAN is what you want next
        if not was and S.cf and editable() and tool=="select" then tool="pan" end
    elseif op=="clearoff" then
        -- every entry the view hides, dropped: the same ones the server dropped (same ink, same
        -- chart, same native frame); the count left proves it
        local n=B.uint(arg,B.OBJECTS)
        if not n then return false end
        local shown={}
        for _,v in ipairs(S.ids) do shown[v]=true end
        local ents,eids,erows={},{},{}
        for i,v in ipairs(S.eids) do
            if shown[v] then ents[#ents+1]=S.ents[i];eids[#eids+1]=v;erows[#erows+1]=S.erows[i] end
        end
        if #ents~=n or not reframe(nil,ents) then return false end
        S.ents,S.eids,S.erows=ents,eids,erows
    elseif op=="clear" then
        if arg~="" then return false end
        S.ents,S.eids,S.erows,S.rows,S.ids,S.hidden,selected,canvas_sel,undo_n={},{},{},{},{},0,nil,nil,0
    else return false end
    return true
end
local function send_pan(dx,dy)
    local c=B.pan(S.cf,dx,dy)
    if c then chart_request(c) end
end
-- A height or a pan made while the previous chart request is unanswered waits for its answer;
-- a height always goes (the last one of a drag is never lost), a pan only on the same span.
local function flush_chart()
    if chart_busy() or not S or not S.cf or loading or not editable() then return end
    if qz then
        local z=qz;qz=nil
        if z~=S.cf.z then chart_request({map=S.cf.map,cx=S.cf.cx,cy=S.cf.cy,z=z,span=S.cf.span});return end
    end
    if not qpan then return end
    local q=qpan;qpan=nil
    -- board units are relative to the span the pan was dragged at: a zoom answered in between
    -- makes them mean something else, so that pan is dropped
    if S.cf.span==q.span then send_pan(q.dx,q.dy) end
end

-- What an undo's delta does, in words: {id, text, gone} or nil. Read BEFORE the delta is
-- applied (a removed object's row is still there).
local WORD={t="Marker",a="Arrow",l="Label",s="Drawing"}
local function undo_words(op,arg)
    local id,row,existed
    if op=="del" then
        id=B.uint(arg,1000000)
        for i,v in ipairs(S.eids) do if v==id then row=S.erows[i] end end
    elseif op=="set" then
        local _,r=B.entry(arg);row=r;id=r and B.rowid(r)
        for _,v in ipairs(S.eids) do if v==id then existed=true end end
    end
    if not row or not id then return nil end
    local ty,_,lab=obj_row(row)
    local w=WORD[ty] or "Object"
    if lab~="" then w=w.." "..lab end
    if op=="del" then return {id=id,text=w.." removed",gone=true} end
    return {id=id,text=w..(existed and " moved back" or " put back")}
end
local function message(wire)
    if type(wire)~="string" or #wire>2048 or string.sub(wire,1,4)~="HT4|" or string.byte(wire,6)~=124 then return end
    local kind=string.sub(wire,5,5)
    local n=NF[kind];if not n then return end
    local f=B.split(wire,124,n)
    if #f~=n then return end
    local a=B.uint(f[3],LIMIT)
    if not a or a>seq then return end                -- an answer to a request this VM never sent
    if a>ack then ack=a end
    local was_placed,was_counted=placed[a],counted[a]
    -- the first message that answers an UNDO (its delta, or a refusal) is the undo's own: later
    -- ones carrying the same ack are other members' edits
    local undoing=undo_seq>0 and a==undo_seq
    if undoing then undo_seq=0 end
    for k in pairs(placed) do if k<=ack then placed[k]=nil end end   -- at most INFLIGHT entries
    for k in pairs(counted) do if k<=ack then counted[k]=nil end end
    if kind=="A" then
        local code=f[4]
        if was_counted and undo_n>0 then undo_n=undo_n-1 end      -- not stacked: nothing to undo
        if code=="stale" and was_placed then
            -- an add or move drawn on the view before the last re-chart: not placed
            flash={tone="notice",text="The map moved. Try again."}
        else
            -- refused for speed: what waited for this answer is dropped, or it would be sent
            -- straight back into the same refusal
            if code=="rate_limited" then qpan,qz=nil,nil end
            -- the slot holds a table this player was not shown (or no longer is: another account
            -- logged in): ask, naming what is there NOW, so the slots are read again
            if code=="occupied" and S and replace_slot then screen="confirm";request("slots","",0,0) end
            if code=="saved" and S then screen="table";slots=nil end
            if code=="changed" and S then screen="save";slots=nil;request("slots","",0,0) end
            if code=="not_member" and S then resync() end
            if code=="unsaved" and S then confirm_leave=true end
            if code=="undo_empty" then undo_n=0 end
            say(code)
        end
    elseif kind=="L" then
        local rows=parse_lobby(f[6]);local seats=B.uint(f[5],64)
        if not rows or not seats then return end
        lobby,lseated=rows,seats
        if S or loading then drop_table() end
        if f[4]~="update" and f[4]~="ready" and f[4]~="sync" then say(f[4]) end
    elseif kind=="S" then
        slots={}
        for i=1,4 do local v=f[4+i];slots[i]=(v=="-" or v=="?" or v=="!") and v or (B.title(v,32) and B.clean(v,32,"Untitled") or "!") end
        slots_why=f[4]
        if f[4]=="login" or f[4]=="unavailable" then say(f[4]) end
    elseif kind=="B" then
        local id,rev,count,pages,you=B.uint(f[5],LIMIT),B.uint(f[6],LIMIT),B.uint(f[9],B.OBJECTS),B.uint(f[10],8),B.uint(f[8],LIMIT)
        if not id or id<1 or not rev or rev<1 or not count or not pages or not you or not ROLE[f[7]] or not B.title(f[11],32) or #f[12]>96 then return end
        if (count==0)~=(pages==0) then return end
        loading={id=id,rev=rev,role=f[7],you=you,count=count,pages=pages,parts={},title=f[11],chart=f[12],code=f[4]}
        if pages==0 then finish() else return end   -- pages follow in this same burst
    elseif kind=="P" then
        local L=loading
        if not L or B.uint(f[4],LIMIT)~=L.id or B.uint(f[5],LIMIT)~=L.rev or B.uint(f[6],8)~=#L.parts+1 then return end
        L.parts[#L.parts+1]=f[7]
        if #L.parts<L.pages then return end
        finish()
    elseif kind=="R" then
        if not S or B.uint(f[4],LIMIT)~=S.id then return end
        local m=parse_members(f[8]);if not m then return end
        local ev=f[5]~="" and B.split(f[5],44,2) or nil
        if ev and (#ev~=2 or (ev[1]~="left" and ev[1]~="gave") or not B.title(ev[2],20)) then return end
        if (f[6]~="0" and f[6]~="1") or (f[7]~="0" and f[7]~="1") then return end
        S.members,S.open,S.aurebesh=m,f[6]=="1",f[7]=="1"
        for _,v in ipairs(m) do if v.num==S.you then S.share=v.share;if v.role~=S.role then set_role(v.role) end end end
        if msel and not member_by_num(msel) then msel,own_confirm=nil,false end
        if ev then                                   -- the owner left, or gave the table away
            local who=B.clean(ev[2],20,"Player")
            for _,v in ipairs(m) do
                if v.role=="owner" then
                    if ev[1]=="left" then
                        flash={tone="notice",text=v.num==S.you and who.." left. You now run this table." or who.." left. "..v.name.." now runs this table."}
                    else
                        flash={tone="notice",text=v.num==S.you and who.." made you the owner of this table." or who.." made "..v.name.." the owner."}
                    end
                    notice=flash
                end
            end
        end
    elseif kind=="D" then
        if not S or loading or B.uint(f[4],LIMIT)~=S.id then return end
        local rev=B.uint(f[5],LIMIT);if not rev then return end
        if rev<=S.rev then return end
        if rev~=S.rev+1 then resync();return end        -- a gap: ask for the whole table
        local said=undoing and undo_words(f[6],f[7])
        if not apply(f[6],f[7]) then resync();return end
        S.rev=rev;confirm_clear,confirm_off=false,false
        if said then
            -- an undone edit may be anywhere: say what it was, and when the view does not show it
            local shown=false
            for _,v in ipairs(S.ids) do if v==said.id then shown=true end end
            flash={tone="holo",text="Undone: "..said.text..((said.gone or shown) and "." or ", off this view.")}
        end
    elseif kind=="G" then
        if not S or B.uint(f[4],LIMIT)~=S.id then return end
        local x,y=B.uint(f[5],1000),B.uint(f[6],1000)
        if not x or not y or not B.title(f[7],20) then return end
        if viewing then sf.board_ping(x,y,f[7]) end
        -- the pill (shown only while the window is minimised) names the sender until the next
        -- open or action; the echo of your own ping leaves it alone
        local who,me=B.clean(f[7],20,"Player"),member_by_num(S.you)
        if not (me and me.name==who) then ping_note="Ping: "..who;render() end
        return
    elseif kind=="M" then
        if not S or B.uint(f[4],LIMIT)~=S.id or not B.marks(f[5]) then return end
        if viewing then sf.board_marks(f[5]) end
        return
    elseif kind=="V" then
        -- the display this table shows on: number (0 none), presenter, why it changed
        if not S or B.uint(f[4],LIMIT)~=S.id then return end
        local n=B.uint(f[5],9999);if not n then return end
        if f[6]~="" and not B.title(f[6],20) then return end
        if f[7]~="" and not DSPWHY[f[7]] then return end
        -- presenting shows as the lit PRESENT icon and the rail's "On screen" line, so only an
        -- END is worded (and kept for the next open, as a hand-over is)
        S.dsp,S.dspby=n,n>0 and B.clean(f[6],20,"") or ""
        if n==0 and f[7]~="" then flash={tone=f[7]=="stop" and "muted" or "notice",text=DSPWHY[f[7]]};notice=flash end
    end
    if auto_here and S and not loading and not busy() then auto_here=false;chart_here(false) end
    flush_chart()
    show_board();render()
end

-- ---------------------------------------------------------------- actions
local function prompt(kind,title,initial,max)
    serial=serial+1
    local id="ht_"..kind.."_"..serial
    if sf.input(id,title,initial,max) then input={id=id,kind=kind} else flash={tone="bad",text="Text entry is unavailable."} end
end
local function split_action(id)
    local p=B.split(id,95,3)
    return p[1],p[2]
end
-- The text for a new marker ("t") or arrow ("a"): none, or the next number / letters after the
-- highest already at the table for that type (off the view too, so a count never restarts).
local function auto_label(kind)
    if mtext=="" then return "" end
    local top=0
    for _,row in ipairs(S.erows) do
        if B.rowtype(row)==kind then
            local lab=B.split(row,44,8)[8]
            local v
            if mtext=="#" then v=B.uint(lab or "",9999) else v=B.unletters(lab) end
            if v and v>top then top=v end
        end
    end
    if mtext=="#" then return top<9999 and tostring(top+1) or "" end
    return B.letters(top+1) or ""
end
local function measure(x,y,x2,y2)
    if not S.cf then flash={tone="bad",text="Measuring needs a map chart."};return end
    local d=B.measure(S.cf,x,y,x2,y2)
    if viewing then sf.board_ping(x2,y2,d.." units") end
    flash={tone="holo",text="Distance: "..d.." units."}
end
-- Typed text: anything outside the title charset becomes a space (never refused); say so.
local function typed(value,max)
    local t=B.sanitize(value,max)
    if t and t~=value then flash={tone="notice",text="Placed as '"..t.."': only letters, numbers, spaces, dots, hyphens and underscores are kept."} end
    return t
end
-- The map whose spawns and bounds the map controls use: the chart's, else the loaded map.
local function chart_map_name() return S.cf and S.cf.map or my_map() end
local function chart_whole()
    local map=chart_map_name()
    if not map then flash={tone="bad",text="No map data here. Try again in a moment."};return end
    local m=map_info(map,true)
    if not m.t then
        if m.why=="loading" then pick_map=map;flash={tone="muted",text="Reading "..map.."."} else flash={tone="bad",text=info_word(map,m.why)} end
        return
    end
    local z=S.cf and S.cf.map==map and S.cf.z or nil
    if not z and map==my_map() then local h=sf.chart_here();if h and h.z then z=h.z+40 end end
    chart_request(whole_chart(m.t,z))
end
local function chart_spawn()
    local map=chart_map_name()
    local m=map and map_info(map,true)
    if not m or not m.t or #m.t.spawns==0 then flash={tone="bad",text="No spawn points are known on this map."};return end
    local i=(spawn_i[map] or 0)%#m.t.spawns+1
    spawn_i[map]=i
    local s=m.t.spawns[i]
    chart_request({map=map,cx=B.clampw(s.x),cy=B.clampw(s.y),z=B.clampw(s.z+40),span=2048})
    flash={tone="muted",text="Spawn point "..i.." of "..#m.t.spawns.." on "..map.."."}
end
-- A map picked in PICK MAP (or its bounds now known): chart it whole.
local function picked(map)
    pick_map=map
    local m=map_info(map,true)
    if m.t then
        pick_map=nil
        if S and editable() then chart_request(whole_chart(m.t,nil));flash={tone="holo",text="Charting "..map.."."} end
    elseif m.why=="loading" then flash={tone="muted",text="Loading "..map..". This takes a moment."}
    else pick_map=nil;flash={tone="bad",text=info_word(map,m.why)} end
end

return {
    open=function()
        up=true;flash=S and notice or nil;notice=nil;ping_note=nil
        if not S then screen=screen=="load" and "load" or "lobby";request("sync","",0,0)
        elseif screen=="confirm" then screen="table" end
        show_board();render()
    end,
    close=function()
        up=false;input=nil;ping_note=nil
        -- closing the window (not hiding it) stops position sharing: no window, no indicator;
        -- in the lobby it gives the place back
        if S then
            if S.share then at("share","0") end
        elseif not offline and seq>0 then request("bye","",0,0) end
        if viewing then viewing,last_view=false,nil;sf.board_view() end
    end,
    action=function(id,detail)
        if type(id)~="string" or not EN[id] then return end
        flash,notice,ping_note=nil,nil,nil
        if id~="clear" then confirm_clear=false end
        if id~="clearoff" then confirm_off=false end
        if id~="leave" then confirm_leave=false end
        if id~="mown" then own_confirm=false end
        local verb,arg=split_action(id)
        if id=="objs" or id=="odel" then
            -- a list row: "row <n> <rev>" (flash it) or a row button "objs <n> <rev>" (erase it);
            -- n is the board order of THIS revision, so an older one is ignored
            local f=B.split(type(detail)=="string" and detail or "",32,3)
            local n,r=B.uint(f[2] or "",48),B.uint(f[3] or "",LIMIT)
            if S and n and r==S.rev%999999999 and S.rows[n] then
                if id=="objs" then
                    local x,y=obj_point(n)
                    local ty,_,lab=obj_row(S.rows[n])
                    if x and y and viewing then sf.board_ping(x,y,lab~="" and cut(lab,20) or (ty=="s" and "Drawing" or "Here")) end
                elseif editable() then
                    local oid=S.ids[n]
                    if oid and edit("del",tostring(oid)) then count_edit() end
                end
            end
            show_board();render()
            return
        end
        if verb=="z" then
            -- the height bar: every report is "the value is now v"; near a floor level it snaps
            local v=B.uint(type(detail)=="string" and detail or "",1000000)
            if v and S and S.cf then set_z(snap(v-OFF)) end
            show_board();render()
            return
        end
        if verb=="retry" or verb=="refresh" then
            offline=false;resync_at=0;slots=nil
            if screen=="save" or screen=="confirm" then screen="table" end
            request("sync","",S and S.id or 0,S and S.rev or 0)
            if screen=="load" then request("slots","",0,0) end
        elseif not S then
            if verb=="new" then request("create",default_name(),0,0)
            elseif verb=="load" then screen="load";slots=nil;request("slots","",0,0)
            elseif verb=="back" then screen="lobby"
            elseif verb=="join" then local n=B.uint(arg or "",LIMIT);if n then request("join","",n,0) end
            elseif verb=="lslot" then local n=B.uint(arg or "",4);if n then request("load",tostring(n),0,0) end end
        elseif verb=="tool" then
            if arg and allowed(arg) then
                if arg=="label" then prompt("label","Label text",label_text or "",24)
                else tool=arg end
                selected,measure_a=nil,nil
            end
        elseif verb=="col" then colour=B.uint(arg or "",5) or colour
        elseif verb=="mtext" then mtext=mtext=="#" and "@" or (mtext=="@" and "" or "#")
        elseif id=="chart_here" then chart_here(true)
        elseif id=="chart_whole" then chart_whole()
        elseif id=="chart_spawn" then chart_spawn()
        elseif verb=="pick" then
            if not sf.map_pick("ht_map",chart_map_name()) then flash={tone="bad",text="The map list cannot open now."} end
        elseif verb=="zoom" and S.cf then
            local c=B.zoom(S.cf,arg=="in" and 1 or -1,500,500)
            if c then chart_request(c) end
        elseif verb=="floor" then floor_step(arg=="up" and 1 or -1)
        elseif verb=="clear" then
            if confirm_clear then confirm_clear=false;at("clear","")
            else
                confirm_clear=true
                flash={tone="notice",text="Click CLEAR again to erase every object for everyone"..
                    (S.hidden>0 and (", "..S.hidden.." off this view too.") or ".")}
            end
        elseif verb=="clearoff" then
            if confirm_off then confirm_off=false;at("clearoff","")
            else
                confirm_off=true
                flash={tone="notice",text="Click CONFIRM to erase the "..S.hidden..(S.hidden==1 and " object" or " objects").." off this view for everyone."}
            end
        elseif verb=="msel" then
            local n=B.uint(arg or "",LIMIT)
            if n and msel==n then msel=nil elseif n then msel=n end
        elseif verb=="mrole" then
            local m=msel and member_by_num(msel)
            if m then at("role",m.num..","..(m.role=="view" and "edit" or "view")) end
        elseif verb=="mown" then
            local m=msel and member_by_num(msel)
            if m and own_confirm then own_confirm=false;msel=nil;at("own",tostring(m.num))
            elseif m then own_confirm=true;flash={tone="notice",text="Click CONFIRM to make "..m.name.." the owner. You stay as an editor."} end
        elseif verb=="open" then at("open",detail=="on" and "1" or "0")
        elseif verb=="share" then at("share",detail=="on" and "1" or "0")
        elseif verb=="aurebesh" then at("aurebesh",detail=="on" and "1" or "0")
        elseif verb=="present" then at("present",S.dsp>0 and "0" or "1")
        elseif verb=="save" then
            if screen=="save" then screen="table" else screen="save";slots=nil;request("slots","",0,0) end
        elseif verb=="sslot" then
            local n=B.uint(arg or "",4)
            if n and slots and slots[n]=="-" then replace_slot=n;at("save",tostring(n))
            elseif n then replace_slot=n;screen="confirm" end
        elseif verb=="replace" then if replace_slot then at("replace",tostring(replace_slot)) end
        elseif verb=="tablev" then screen="table"
        elseif verb=="rename" then prompt("rename","Table name",S.title,32)
        elseif verb=="undo" then if edit("undo","") then undo_n=undo_n-1;undo_seq=seq end
        elseif verb=="leave" then at("leave",confirm_leave and "1" or "");confirm_leave=false end
        show_board();render()
    end,
    text=function(id,value)
        if not input or id~=input.id then return end
        local kind=input.kind;input=nil
        if kind=="label" then
            local t=typed(value,24)
            if not t then flash={tone="bad",text="Type at least one letter or number."}
            elseif editable() then label_text=t;tool="label";selected=nil end
        else
            local t=typed(value,32)
            if not t then flash={tone="bad",text="Type at least one letter or number."}
            elseif kind=="rename" then if owner() then at("title",t) end end
        end
        show_board();render()
    end,
    text_cancel=function(id) if input and input.id==id then input=nil end end,
    -- PICK MAP answered: chart that map whole (its bounds may still be loading)
    map_pick=function(id,map)
        if id~="ht_map" or not S or not editable() then return end
        flash=nil
        picked(map)
        show_board();render()
    end,
    map_pick_cancel=function() end,
    -- a map this VM asked about is now known (or not installed)
    chart_map=function(map,state)
        MI[map]=nil
        if state=="ready" then map_info(map,true) else MI[map]={why=state} end
        if pick_map==map and S then picked(map) end
        render()
    end,
    -- the canvas's region is scanned: the height bar gets its floors (and a chart made with no
    -- spawn points settles on the highest floor)
    chart_ready=function(map)
        if not S or not S.cf or S.cf.map~=map then return end
        FL,fl_miss=nil,nil
        local f=floors()
        if settle and settle==key_of(S.cf) then
            settle=nil
            if f and #f.floors>0 and editable() then set_z(f.floors[#f.floors]+ABOVE) end
        end
        render()
    end,
    canvas=function(kind,detail)
        if not S or loading or type(detail)~="string" or #detail>200 then return end
        local f=B.split(detail,44,7)
        if B.uint(f[1],LIMIT)~=S.id then return end
        local gr=B.uint(f[2] or "",LIMIT)            -- the revision the gesture started on
        if not gr or gr>S.rev then return end
        local ed=editable()
        flash,ping_note=nil,nil
        if kind=="stroke" then
            if #f~=3 or not ed or tool~="draw" or #f[3]>128 then return end
            if edit("add","s,"..colour..","..f[3],gr) then count_edit() end
        elseif kind=="line" then
            local x,y,x2,y2=B.uint(f[3],1000),B.uint(f[4] or "",1000),B.uint(f[5] or "",1000),B.uint(f[6] or "",1000)
            if #f~=6 or not x or not y or not x2 or not y2 then return end
            if tool=="arrow" and ed then
                if edit("add","a,"..x..","..y..","..x2..","..y2..","..colour..","..auto_label("a"),gr) then count_edit() end
            elseif tool=="measure" then measure(x,y,x2,y2)
            else return end
        elseif kind=="point" then
            local x,y=B.uint(f[3],1000),B.uint(f[4] or "",1000)
            if #f~=4 or not x or not y then return end
            if tool=="ping" then edit("ping",x..","..y)
            elseif tool=="measure" then
                if measure_a then measure(measure_a.x,measure_a.y,x,y);measure_a=nil
                elseif S.cf then
                    measure_a={x=x,y=y}
                    if viewing then sf.board_ping(x,y,"Start") end
                else measure(x,y,x,y) end
            elseif not ed then return
            elseif tool=="marker" then
                if edit("add","t,"..x..","..y..","..x..","..y..","..colour..","..auto_label("t"),gr) then count_edit() end
            elseif tool=="label" then
                if not label_text then flash={tone="bad",text="Click LABEL to type the label first."}
                elseif edit("add","l,"..x..","..y..","..x..","..y..","..colour..","..label_text,gr) then count_edit() end
            elseif tool=="select" then selected=nil
            else return end
        elseif kind=="select" then
            local id=B.uint(f[3],1000000)
            if #f~=3 or not id then return end
            canvas_sel=id
            if tool=="erase" and ed then if edit("del",tostring(id)) then count_edit() end
            elseif tool=="select" then selected=id
            else return end
        elseif kind=="move" then
            -- the canvas reports a drag past 4 units on an object as a move in SELECT and ERASE
            -- alike (both are its "none" tool): only SELECT moves; in ERASE it was a click that
            -- wobbled, so it erases
            local id,x,y=B.uint(f[3],1000000),B.uint(f[4] or "",1000),B.uint(f[5] or "",1000)
            if #f~=5 or not id or not x or not y or not ed then return end
            if tool=="erase" then
                canvas_sel=id
                if edit("del",tostring(id),gr) then count_edit() end
            elseif tool=="select" then
                canvas_sel=id
                if edit("move",id..","..x..","..y,gr) then count_edit() end
            else return end
        elseif kind=="pan" then
            local dx,dy=B.int(f[3],-1000,1000),B.int(f[4] or "",-1000,1000)
            if #f~=4 or not dx or not dy or not ed or tool~="pan" or not S.cf then return end
            if chart_busy() then
                local q=qpan or {dx=0,dy=0,span=S.cf.span}
                qpan={dx=math.max(-4000,math.min(4000,q.dx+dx)),dy=math.max(-4000,math.min(4000,q.dy+dy)),span=q.span}
            else send_pan(dx,dy) end
        elseif kind=="zoom" then
            local x,y=B.uint(f[4] or "",1000),B.uint(f[5] or "",1000)
            local dir=f[3]=="1" and 1 or (f[3]=="-1" and -1 or nil)
            if #f~=5 or not dir or not x or not y or not ed then return end
            if not S.cf then flash={tone="muted",text="Chart the map first to zoom."}
            elseif chart_busy() then return               -- one chart request at a time: extra notches drop
            else local c=B.zoom(S.cf,dir,x,y);if c then chart_request(c) end end
        else return end
        show_board();render()
    end,
    message=message
}
