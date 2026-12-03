-- Holo Table server, protocol 4 (FORMAT.md). Authoritative for every board, member, role and
-- object id. Clients send intent (HQ4 requests); the server validates each one, answers EVERY
-- request explicitly (an answer, a refusal, or a delta/snapshot that carries the ack), and
-- sends content edits to members as small deltas that carry the new content revision.
--
-- INK (0.7.0): the table keeps every object as an ENTRY "<home>~<row>" (b.ents, ids b.eids):
-- its row in the board coordinates of the chart it was drawn on. What the table SHOWS (b.rows,
-- b.ids: the HBD2 rows on the current chart) is always sf.board_frame of the entries, so a pan,
-- a zoom or another map hides ink and brings it back; nothing is dropped by moving the view.
--
-- Budgets (64 host calls, 100,000 instructions per event): no loop here walks a board page or
-- a document. Rows and entries are opaque canonical strings validated and transformed natively
-- (sf.board_row / sf.board_parse / sf.board_ink / sf.board_frame); the worst cases are counted
-- in FORMAT.md.
local LIMIT=B.LIMIT
local MAX_PEERS,MAX_SEATED,MAX_BOARDS,MAX_MEMBERS,MAX_OBJECTS=32,16,4,B.MEMBERS,B.OBJECTS
local MAX_REQUEST=256          -- bytes of one HQ4 request
local PAGE=1900                -- bytes of rows in one P message (whole message < 2048)
local BURST,RATE=12,4          -- per participant: token bucket size, tokens per second
local COST={sync=3,slots=4,save=4,replace=4,load=4,create=2,join=2,ping=2,chart=2,present=2}
local COST_HEIGHT=1            -- a chart that changes only the slice height (the height bar's scrub)
local UNDO=8                   -- per member: own edits that can be undone
local Z_ABOVE,Z_BELOW=160,240  -- position sharing: player z within [chart z - 240, chart z + 160]

-- peer -> {name,seq,tokens,t,seen}: every connected installer (bounded by the host). The rate
-- bucket lives here, not on the participant, so releasing a place (`bye`) never refills it.
-- name: the connect name, kept current by the identity event and re-read (renamed) whenever the
-- player puts their name in front of others (seated, a ping, presenting, giving or leaving).
-- seen: saved slot -> the version this player was last shown, under account acct (seen_for).
local conn={}
-- peer -> participant {num,lobby,board,role,share,col,inst,mk,undo}: admitted when its window
-- first asks (any request), released by `bye` (window closed in the lobby) or disconnect.
local peers,npeers={},0
local boards,nboards,nseated={},0,0
local next_board,next_num=0,0
local lobby_dirty=false
-- Displays (world.display, FORMAT.md *Presenting on a display*): display handle -> the id of
-- the table showing on it. One display per table (b.dsp), and the host's own binding is per
-- PLUGIN, so this map is what keeps two tables off the same screen.
local held={}

local function send(peer,s) return sf.send_to(peer,"HT4|"..s) end
local function answer(peer,code) send(peer,"A|"..conn[peer].seq.."|"..code) end

local function board_ids()     -- ascending: deterministic lobby and tick order
    local ids={}
    for id in pairs(boards) do
        local i=#ids+1
        while i>1 and ids[i-1]>id do ids[i]=ids[i-1];i=i-1 end
        ids[i]=id
    end
    return ids
end
local function lobby_rows()
    local rows={}
    for _,id in ipairs(board_ids()) do
        local b=boards[id]
        rows[#rows+1]=id..","..#b.members..","..conn[b.owner].name..","..(b.cf and b.cf.map or "-")..","..b.title
    end
    return table.concat(rows,";")
end
local function send_lobby(peer,code,rows)
    send(peer,"L|"..conn[peer].seq.."|"..code.."|"..nseated.."|"..(rows or lobby_rows()))
end
local function roster(b)
    local rows={}
    for i,m in ipairs(b.members) do
        local q=peers[m]
        rows[i]=q.num..","..q.role..","..(q.share and "1" or "0")..","..q.col..","..conn[m].name
    end
    return table.concat(rows,";")
end
-- event: "" or "left,<name>" (the owner left and handed the table over) or "gave,<name>" (the
-- owner gave the table away). The new owner is always the roster's `owner` row. The table's
-- settings ride along: everyone may edit, and the table's text in Aurebesh.
local function send_roster(b,event)
    local r=roster(b);local e=event or "";local o=b.open and "1" or "0";local a=b.aurebesh and "1" or "0"
    for _,m in ipairs(b.members) do send(m,"R|"..conn[m].seq.."|"..b.id.."|"..e.."|"..o.."|"..a.."|"..r) end
end
-- Header + pages: the only place a whole board is sent (join, create, load, sync). The pages
-- carry the ENTRIES (all the ink, shown or not); each client frames them itself.
local function send_board(peer,code)
    local p=peers[peer];local b=boards[p.board]
    local pages,cur,len={},{},0
    for _,row in ipairs(b.ents) do
        if len>0 and len+1+#row>PAGE then pages[#pages+1]=table.concat(cur,";");cur={};len=0 end
        cur[#cur+1]=row;len=len+(len>0 and 1 or 0)+#row
    end
    if len>0 then pages[#pages+1]=table.concat(cur,";") end
    local seq=conn[peer].seq
    send(peer,"B|"..seq.."|"..code.."|"..b.id.."|"..b.rev.."|"..p.role.."|"..p.num.."|"..#b.ents.."|"..#pages.."|"..b.title.."|"..b.chart)
    for i,page in ipairs(pages) do send(peer,"P|"..seq.."|"..b.id.."|"..b.rev.."|"..i.."|"..page) end
end
-- The table's board document: title, chart and the objects it SHOWS. Nothing else: no members,
-- roles or shared positions, which is why it is also what a display shows.
local function docof(b) return "HBD2|"..b.title.."|"..b.chart.."|"..table.concat(b.rows,";") end
-- The table's ink (FORMAT.md *Ink*): every object, on chart c (default the table's).
local function inkof(b,c,ents)
    return "HBW1|"..b.title.."|"..(c or b.chart).."|"..(b.aurebesh and "aurebesh" or "-").."|"..table.concat(ents or b.ents,";")
end

-- ------------------------------------------------------------------ displays
-- The display's number for people ("On screen: display 3"): the id in its handle d<id>_<serial>.
local function dsp_num(h) return h and B.uint(B.split(string.sub(h,2),95,2)[1],9999) or 0 end
-- V|ack|board|number|presenter|event: what the table shows on, to one member or all of them.
-- event: "" (state only), "stop" (a member stopped it), "gone" / "taken" / "released" (the
-- host's display event), "lost" (a show was refused), "left" (the presenter left the table).
local function send_dsp(m,b,event)
    send(m,"V|"..conn[m].seq.."|"..b.id.."|"..dsp_num(b.dsp).."|"..(b.dsp and b.dspby or "").."|"..(event or ""))
end
local function dsp_all(b,event) for _,m in ipairs(b.members) do send_dsp(m,b,event) end end
-- Forget the binding (the host has already let go, or is told to here when release is set).
local function dsp_drop(b,event,release)
    if not b.dsp then return end
    if release then sf.display_release(b.dsp) end
    held[b.dsp]=nil;b.dsp,b.dspby,b.presenter=nil,nil,nil
    dsp_all(b,event)
end
-- Every content change re-shows the whole document: the host keeps only the newest and sends
-- at most one a second, so this is cheap on a busy table. A refusal ends the presenting.
local function dsp_show(b)
    if not b.dsp then return end
    local ok,why=sf.display_show(b.dsp,docof(b))
    if not ok then dsp_drop(b,why=="gone" and "gone" or "lost",why~="gone") end
end

-- ------------------------------------------------------------------ names (player.identity)
-- The name other people see for a player: the host's current display name (sf.player_info
-- follows a rename, a login and a character switch), cleaned exactly like the connect name; the
-- stored copy when the host has none to give (the session is ending). One host call.
local function current_name(peer)
    local info=sf.player_info(peer)
    return info and B.clean(info.name,20,"Player") or conn[peer].name
end
-- Re-read a player's name and, when it changed, put it everywhere other people see it: their
-- table's roster (unless the caller sends one itself: quiet), the lobby's "run by" when they own
-- it (the next tick's lobby push), and the "On screen" line when they presented it. Shared
-- positions carry it from the next tick; a ping or a hand-over carries the name of its moment.
-- An unchanged name sends nothing, and neither does a player who is not seated: nobody else
-- shows their name. At most 1 host call + 8 R + 8 V.
local function renamed(peer,quiet)
    local c=conn[peer]
    local n=current_name(peer)
    if n==c.name then return end
    c.name=n
    local p=peers[peer];local b=p and p.board and boards[p.board]
    if not b then return end
    if not quiet then send_roster(b) end
    if b.owner==peer then lobby_dirty=true end
    if b.presenter==peer then b.dspby=n;dsp_all(b,"") end
end

-- One content edit: bump the revision, tell every member (each with their own ack).
local function delta(b,op,arg)
    b.rev=b.rev+1
    for _,m in ipairs(b.members) do send(m,"D|"..conn[m].seq.."|"..b.id.."|"..b.rev.."|"..op.."|"..arg) end
    dsp_show(b)
end
local function find(b,id)            -- index among the SHOWN rows
    for i,v in ipairs(b.ids) do if v==id then return i end end
    return nil
end
local function efind(b,id)           -- index among ALL the entries
    for i,v in ipairs(b.eids) do if v==id then return i end end
    return nil
end
local function set_rows(b,rows)
    local ids={}
    for i,row in ipairs(rows) do ids[i]=B.rowid(row) end
    b.rows,b.ids=rows,ids
end
-- What the table shows: the entries framed on chart c (default the table's). Two host calls.
-- Answers the parsed document and the hidden count, or nil (an entry the native refused).
local function frame(b,c,ents)
    local d,hidden=sf.board_frame(inkof(b,c,ents))
    local t=d and sf.board_parse(d)
    if not t then return nil end
    return t,hidden
end
-- After every content change: the shown rows follow the entries.
local function reframe(b)
    local t,hidden=frame(b)
    if t then set_rows(b,t.rows);b.hidden=hidden else set_rows(b,{});b.hidden=#b.ents end
end
local function eremove(b,k)
    for i=k,#b.ents do b.ents[i]=b.ents[i+1];b.eids[i]=b.eids[i+1] end
end
-- 1 when chart field c differs from the table's chart in its height alone (nothing moves).
local function height_only(b,c)
    local n=b.cf and B.chart(c)
    return n and n.map==b.cf.map and n.cx==b.cf.cx and n.cy==b.cf.cy and n.span==b.cf.span
end
-- Ink nobody has saved since the last content change (any member's save counts). A chart alone is
-- not ink: NEW TABLE charts where its owner stands at once, and leaving that empty table loses nothing.
local function dirty(b) return b.rev~=b.saved and #b.ents>0 end
local function push_undo(p,u)
    local s=p.undo
    s[#s+1]=u
    if #s>UNDO then table.remove(s,1) end
end
local function clear_undo(b) for _,m in ipairs(b.members) do peers[m].undo={} end end

-- ------------------------------------------------------------------ saved tables (storage.player)
-- Slot n is the requester's account key "board.<n>": one HBW1 ink document as a string (0.7.0;
-- an older HBD2 or HBD1 save reads as ink homed on its chart). Answers doc, version, parsed
-- (sf.board_ink): "" and 0 when empty; false (and the version, when there is one) when the key
-- holds something that is not a board, which is kept until a confirmed replace; nil and "login"
-- or "unavailable" when nothing is known, so nothing may be written over it.
local function slot_read(peer,n)
    local v,ver=sf.data.get("account","board."..n,{who=peer})
    if v==nil then
        if ver=="none" then return "",0 end
        if ver=="corrupt" then return false end
        return nil,ver
    end
    local t=type(v)=="string" and sf.board_ink(v)     -- HBW1; an HBD2 or 0.1.0 HBD1 save converted
    if not t then return false,ver end
    return v,ver,t
end
-- A refused put, worded for the client.
local PUT_CODE={login="login",full="full",rate="rate_limited",stale="changed"}
-- The versions this player was shown (conn.seen) belong to the account they were read under
-- (conn.acct). A different live account forgets them, so a REPLACE after logging into another
-- account is asked again instead of landing on a table that account never showed (both slots at
-- version 1 is the common case). info: sf.player_info's answer; nil (unknown) keeps them.
local function seen_for(peer,info)
    local c=conn[peer]
    if info and info.account~=c.acct then c.seen,c.acct={},info.account end
    return c.seen
end

-- Shared positions: only members who switched sharing on, only on the chart's own map and
-- level, only inside the charted square. Never anyone else. The instance rule: a sharer on the
-- home map (instance 0) is shown to every member; a sharer inside an instance only to members
-- who share too and were read in that same instance this pass. Every member gets their own
-- list without their own mark (their canvas draws them as "YOU"); a list is sent while it has
-- marks (they fade 3 s after the last send) and once more when it becomes empty, so a sharer
-- who leaves, stops sharing, dies or becomes hidden (player_origin answers nil) is removed at once.
local function send_marks(b)
    local c=b.cf
    local cand={}
    for _,m in ipairs(b.members) do
        local q=peers[m]
        q.inst=nil
        if c and q.share then
            local x,y,z,map,inst=sf.player_origin(m)
            if x then
                q.inst=inst
                if map==c.map and z>=c.z-Z_BELOW and z<=c.z+Z_ABOVE then
                    local bx,by=B.project(c,x,y)
                    if bx then cand[#cand+1]={m=m,inst=inst,row=bx..","..by..","..q.col..","..conn[m].name} end
                end
            end
        end
    end
    for _,r in ipairs(b.members) do
        local q=peers[r]
        local list={}
        for _,k in ipairs(cand) do
            if k.m~=r and (k.inst==0 or (q.inst~=nil and q.inst==k.inst)) then list[#list+1]=k.row end
        end
        local s=table.concat(list,";")
        if s~="" or q.mk~="" then q.mk=s;send(r,"M|"..conn[r].seq.."|"..b.id.."|"..s) end
    end
end
-- Seat a participant at a table: the lowest seat colour no member uses (1..5; past five
-- members the colours repeat), so a member's mark keeps its colour while they stay seated.
local function seat(peer,b,role)
    renamed(peer)                       -- not seated yet: only refreshes the name it arrives with
    local p=peers[peer]
    local used={}
    for _,m in ipairs(b.members) do used[peers[m].col]=true end
    local col=1
    while used[col] and col<5 do col=col+1 end
    if used[col] then col=#b.members%5+1 end
    b.members[#b.members+1]=peer
    p.board,p.role,p.share,p.col,p.inst,p.mk,p.undo,p.lobby=b.id,role,false,col,nil,"",{},false
    nseated=nseated+1;lobby_dirty=true
end
local function new_board(peer,title,chart,ents,eids,aurebesh)
    next_board=next_board+1
    local b={id=next_board,owner=peer,title=title,chart=chart,cf=B.chart(chart),rev=1,saved=1,chart_rev=0,next_object=0,members={},open=false,
        ents=ents,eids=eids,hidden=0,aurebesh=aurebesh or false}
    reframe(b)
    for _,id in ipairs(b.eids) do if id>b.next_object then b.next_object=id end end
    boards[b.id]=b;nboards=nboards+1
    seat(peer,b,"owner")
    return b
end
-- b.members is in JOIN ORDER (appended on join, removed in place), so "longest-standing" is the
-- lowest index. A leaving owner hands the table over: the longest-standing editor, else the
-- longest-standing member. Only the last member leaving ends the table. A hand-over is a
-- roster change: the content revision never moves.
local function leave(peer,code)
    local p=peers[peer];local b=p and p.board and boards[p.board]
    if not b then if code then p.lobby=true;send_lobby(peer,code) end;return end
    local shared=p.share
    p.board,p.role,p.share,p.inst,p.mk,p.undo=nil,nil,false,nil,"",{}
    nseated=nseated-1;lobby_dirty=true
    local i=1
    while b.members[i] and b.members[i]~=peer do i=i+1 end
    while b.members[i] do b.members[i]=b.members[i+1];i=i+1 end
    -- the presenter leaving (or the table ending) takes the table off its display
    if b.presenter==peer or #b.members==0 then dsp_drop(b,"left",true) end
    if #b.members==0 then
        boards[b.id]=nil;nboards=nboards-1
        if code then p.lobby=true;send_lobby(peer,code) end
        return
    end
    local event
    if b.owner==peer then
        local heir
        for _,m in ipairs(b.members) do if not heir and peers[m].role=="edit" then heir=m end end
        heir=heir or b.members[1]
        b.owner=heir;peers[heir].role="owner";event="left,"..current_name(peer)
    end
    send_roster(b,event)
    if shared then send_marks(b) end           -- a leaver's position stops at once
    if code then p.lobby=true;send_lobby(peer,code) end
end
local function admit(peer)
    if npeers>=MAX_PEERS then return nil end
    next_num=next_num+1;npeers=npeers+1
    local p={num=next_num,lobby=true,share=false,mk="",undo={}}
    peers[peer]=p
    return p
end
local function title_arg(s)
    local t=B.clean(s,32)
    if not t or t~=s or not B.title(t,32) then return nil end
    return t
end
local function xy(s,n)        -- "a,b[,c]" of canonical integers 0..1000 (first may be an id)
    local f=B.split(s,44,n+1)
    if #f~=n then return nil end
    return f
end
local function member_by_num(b,num)
    for _,m in ipairs(b.members) do if peers[m].num==num then return m end end
    return nil
end

-- ------------------------------------------------------------------ requests
local function on_board(peer,p,b,action,arg,rev)
    local role=p.role
    local editor=role=="owner" or role=="edit"
    if action=="ping" then
        local f=xy(arg,2);local x=f and B.uint(f[1],1000);local y=f and B.uint(f[2],1000)
        if not x or not y then answer(peer,"invalid");return end
        renamed(peer)                         -- a roster that still shows an old name first
        for _,m in ipairs(b.members) do send(m,"G|"..conn[m].seq.."|"..b.id.."|"..x.."|"..y.."|"..conn[peer].name) end
        -- mirrored on the table's display (the host paces it; a refused one is simply not shown)
        if b.dsp then sf.display_ping(b.dsp,x,y,conn[peer].name) end
    elseif action=="share" then
        if arg~="0" and arg~="1" then answer(peer,"invalid");return end
        local on=arg=="1"
        if on==p.share then answer(peer,"ok");return end
        p.share=on;send_roster(b)
        if not on then send_marks(b) end      -- stop at once: the next lists leave them out
    elseif action=="role" then
        if role~="owner" then answer(peer,"owner_only");return end
        local f=xy(arg,2);local num=f and B.uint(f[1],LIMIT);local to=f and f[2]
        if not num or (to~="edit" and to~="view") then answer(peer,"invalid");return end
        local t=member_by_num(b,num)
        if not t then answer(peer,"member_gone");return end
        if t==peer then answer(peer,"invalid");return end
        if peers[t].role==to then answer(peer,"ok");return end
        peers[t].role=to;send_roster(b)
    elseif action=="own" then
        if role~="owner" then answer(peer,"owner_only");return end
        local num=B.uint(arg,LIMIT);local t=num and member_by_num(b,num)
        if not num then answer(peer,"invalid");return end
        if not t then answer(peer,"member_gone");return end
        if t==peer then answer(peer,"ok");return end
        renamed(peer,true)                    -- the roster below carries it
        p.role="edit";peers[t].role="owner";b.owner=t;lobby_dirty=true
        send_roster(b,"gave,"..conn[peer].name)
    elseif action=="open" then
        if role~="owner" then answer(peer,"owner_only");return end
        if arg~="0" and arg~="1" then answer(peer,"invalid");return end
        local on=arg=="1"
        if on==b.open then answer(peer,"ok");return end
        b.open=on
        if on then for _,m in ipairs(b.members) do if peers[m].role=="view" then peers[m].role="edit" end end end
        send_roster(b)
    elseif action=="aurebesh" then
        -- the table's text (labels, marker and arrow text) in Aurebesh for everyone at it; saved
        -- with the table, so a change counts as unsaved work
        if role~="owner" then answer(peer,"owner_only");return end
        if arg~="0" and arg~="1" then answer(peer,"invalid");return end
        local on=arg=="1"
        if on==b.aurebesh then answer(peer,"ok");return end
        b.aurebesh=on;b.saved=0;send_roster(b)
    elseif action=="title" then
        if role~="owner" then answer(peer,"owner_only");return end
        local t=title_arg(arg);if not t then answer(peer,"invalid");return end
        if t==b.title then answer(peer,"ok");return end
        b.title=t;lobby_dirty=true;delta(b,"title",t)
    elseif action=="clear" then
        if role~="owner" then answer(peer,"owner_only");return end
        if arg~="" then answer(peer,"invalid");return end
        if rev~=b.rev then answer(peer,"stale");return end    -- never wipe ink the owner has not seen
        if #b.ents==0 then answer(peer,"ok");return end
        b.ents,b.eids={},{};reframe(b);clear_undo(b);delta(b,"clear","")
    elseif action=="clearoff" then
        -- CLEAR OFF VIEW: every entry the table's view hides, in one delta (each member drops the
        -- same entries: they frame the same ink on the same chart). Like clear, it must name the
        -- current revision, so it never erases ink its owner has not seen counted.
        if role~="owner" then answer(peer,"owner_only");return end
        if arg~="" then answer(peer,"invalid");return end
        if rev~=b.rev then answer(peer,"stale");return end
        if b.hidden==0 then answer(peer,"ok");return end
        local shown={}
        for _,id in ipairs(b.ids) do shown[id]=true end
        local ents,eids={},{}
        for i,id in ipairs(b.eids) do if shown[id] then ents[#ents+1]=b.ents[i];eids[#eids+1]=id end end
        b.ents,b.eids=ents,eids;reframe(b)
        delta(b,"clearoff",tostring(#b.ents))
    elseif action=="save" or action=="replace" then
        -- save fills an empty slot only; replace overwrites exactly the version this player was
        -- last shown for it (slots, or an `occupied` answer), so it never replaces unseen work
        local slot=B.uint(arg,4)
        if not slot or slot<1 then answer(peer,"invalid");return end
        local d,ver=slot_read(peer,slot)
        if d==nil then answer(peer,ver=="login" and "login" or "save_failed");return end   -- unavailable: never overwrite
        local seen,cur=seen_for(peer,sf.player_info(peer)),ver or false
        if action=="save" and d~="" then seen[slot]=cur;answer(peer,"occupied");return end
        if action=="replace" and seen[slot]~=cur then
            -- never shown: ask first; shown, but it changed since: look again
            if seen[slot]==nil then seen[slot]=cur;answer(peer,"occupied") else seen[slot]=nil;answer(peer,"changed") end
            return
        end
        local doc=inkof(b)                                -- all the ink, shown or not
        if not sf.board_ink(doc) then answer(peer,"save_failed");return end
        local v,why=sf.data.put("account","board."..slot,doc,{who=peer,version=ver})   -- no version: a corrupt key
        if v then b.saved=b.rev;seen[slot]=v;answer(peer,"saved");return end
        if why=="stale" then seen[slot]=nil end
        answer(peer,PUT_CODE[why] or "save_failed")
    elseif not editor then answer(peer,"read_only")
    elseif action=="present" then
        -- PRESENT (1): the display nearest the requester, who must be standing by it (the host's
        -- acting-actor rule: this message's sender is the only player it may look up). STOP (0).
        if arg~="0" and arg~="1" then answer(peer,"invalid");return end
        if arg=="0" then
            if not b.dsp then answer(peer,"ok");return end
            dsp_drop(b,"stop",true);return
        end
        if b.dsp then answer(peer,"ok");return end
        local h,why=sf.display_near(peer)
        if not h then answer(peer,why=="none" and "dsp_none" or "dsp_denied");return end
        if held[h] then answer(peer,"dsp_busy");return end            -- another table shows on it
        local ok,no=sf.display_show(h,docof(b))
        if not ok then answer(peer,"dsp_"..(no=="busy" and "busy" or no=="gone" and "none" or "denied"));return end
        renamed(peer)
        b.dsp,b.dspby,b.presenter=h,conn[peer].name,peer;held[h]=b.id
        dsp_all(b,"")
    elseif (action=="add" or action=="move") and rev<b.chart_rev then
        -- drawn on the view before the last re-chart: its board points belong to the old view
        answer(peer,"stale")
    elseif action=="add" then
        if #arg>200 then answer(peer,"invalid");return end
        local row=sf.board_row("1,"..arg)
        if not row then answer(peer,"invalid");return end
        if #b.ents>=MAX_OBJECTS or b.next_object>=1000000 then answer(peer,"objects_full");return end
        b.next_object=b.next_object+1
        local e=b.chart.."~"..b.next_object..string.sub(row,2)   -- drawn on this chart: its home
        b.ents[#b.ents+1]=e;b.eids[#b.eids+1]=b.next_object
        reframe(b)
        push_undo(p,{op="del",id=b.next_object})
        delta(b,"set",e)
    elseif action=="move" then
        local f=xy(arg,3);local id=f and B.uint(f[1],1000000);local x=f and B.uint(f[2],1000);local y=f and B.uint(f[3],1000)
        if not id or not x or not y then answer(peer,"invalid");return end
        local i=find(b,id);if not i then answer(peer,"missing");return end
        local r=B.split(b.rows[i],44,8)
        if r[2]=="s" then answer(peer,"not_movable");return end
        local x1,y1,x2,y2=B.uint(r[3],1000),B.uint(r[4],1000),B.uint(r[5],1000),B.uint(r[6],1000)
        local nx2,ny2=x+x2-x1,y+y2-y1
        if nx2<0 or nx2>1000 or ny2<0 or ny2>1000 then answer(peer,"invalid");return end
        if x==x1 and y==y1 then answer(peer,"ok");return end
        local row=sf.board_row(r[1]..","..r[2]..","..x..","..y..","..nx2..","..ny2..","..r[7]..","..r[8])
        local k=efind(b,id)
        if not row or not k then answer(peer,"invalid");return end
        -- moved on this chart: re-homed here (an arrow cut by the view keeps the part shown)
        local e=b.chart.."~"..row
        push_undo(p,{op="set",id=id,ent=b.ents[k]})
        b.ents[k]=e;reframe(b);delta(b,"set",e)
    elseif action=="del" then
        local id=B.uint(arg,1000000);local k=id and efind(b,id)
        if not k then answer(peer,id and "missing" or "invalid");return end
        push_undo(p,{op="put",id=id,ent=b.ents[k]})
        eremove(b,k);reframe(b)
        delta(b,"del",tostring(id))
    elseif action=="undo" then
        -- the requester's own last edit: an add is deleted, a delete or move puts the row back
        if arg~="" then answer(peer,"invalid");return end
        local u=table.remove(p.undo)
        if not u then answer(peer,"undo_empty");return end
        -- entries, not shown rows: an undone edit goes back to its own world place
        local k=efind(b,u.id)
        if u.op=="del" then
            if not k then answer(peer,"undo_gone");return end
            eremove(b,k);reframe(b)
            delta(b,"del",tostring(u.id))
        elseif u.op=="put" then
            if k then answer(peer,"undo_gone");return end
            if #b.ents>=MAX_OBJECTS then answer(peer,"objects_full");return end
            b.ents[#b.ents+1]=u.ent;b.eids[#b.eids+1]=u.id;reframe(b)
            delta(b,"set",u.ent)
        else
            if not k then answer(peer,"undo_gone");return end
            if b.ents[k]==u.ent then answer(peer,"ok");return end
            b.ents[k]=u.ent;reframe(b);delta(b,"set",u.ent)
        end
    elseif action=="chart" then
        -- A chart change only moves the VIEW: the entries stay where they were drawn, and the
        -- new view shows whatever of them lands on it (sf.board_frame). Nothing is dropped, so
        -- nothing is asked: a pan, a zoom or another map is never held back.
        local c=arg
        if #c>96 then answer(peer,"invalid");return end
        if c==b.chart then answer(peer,"ok");return end
        local ents=B.rehome(b.ents,b.chart,c)   -- ink drawn before the first chart is homed on it
        local t,hidden=frame(b,c,ents)
        if not t or t.chart~=c then answer(peer,"invalid");return end
        -- undo stacks always stay (they hold entries, which a view change never touches); a
        -- height-only change also leaves chart_rev: an add or move drawn on the previous height
        -- is still on the right place
        local zonly=height_only(b,c)
        local newmap=not b.cf or not B.chart(c) or B.chart(c).map~=b.cf.map
        b.ents=ents;set_rows(b,t.rows);b.hidden=hidden
        -- undo outlives a view change, so the entries it would put back are homed too: else an
        -- undone delete from before the first chart would come back with no world place
        if b.chart=="-" and c~="-" then
            for _,m in ipairs(b.members) do
                for _,u in ipairs(peers[m].undo) do if u.ent then u.ent=B.rehome1(u.ent,c) end end
            end
        end
        b.chart,b.cf=c,B.chart(c)
        if newmap then lobby_dirty=true end
        -- every client holds the same entries and frames them on the same chart, natively and
        -- exactly; the shown-row count lets it check the result (a mismatch resyncs)
        delta(b,"rechart",#b.rows..","..c)
        if not zonly then b.chart_rev=b.rev end
        send_marks(b)
    else answer(peer,"invalid") end
end

local function on_request(peer,p,f)
    local c=conn[peer]
    local seq,id,rev=B.uint(f[2],LIMIT),B.uint(f[3],LIMIT),B.uint(f[4],LIMIT)
    if #f~=6 or f[1]~="HQ4" or not seq or seq<1 or not id or not rev then answer(peer,"invalid");return end
    if seq<=c.seq then answer(peer,"duplicate");return end
    c.seq=seq
    local action,arg=f[5],f[6]
    local now=sf.now()
    local tokens=c.tokens+(now-c.t)*RATE
    if tokens>BURST then tokens=BURST end
    c.t=now
    local cost=COST[action] or 1
    if action=="chart" and p.board and boards[p.board] and height_only(boards[p.board],f[6]) then cost=COST_HEIGHT end
    if tokens<cost then c.tokens=tokens;answer(peer,"rate_limited");return end
    c.tokens=tokens-cost
    local b=p.board and boards[p.board]
    if action=="sync" then
        if b then
            send_board(peer,"sync");send_roster(b)
            if b.dsp then send_dsp(peer,b,"") end
        else p.lobby=true;send_lobby(peer,"sync") end
    elseif action=="bye" then
        -- the window closed: a participant who is not seated is released (its place frees);
        -- a seated one only stops getting lobby pushes
        if arg~="" then answer(peer,"invalid");return end
        answer(peer,"ok")
        if b then p.lobby=false else peers[peer]=nil;npeers=npeers-1 end
    elseif action=="leave" then
        if arg~="" and arg~="1" then answer(peer,"invalid");return end
        if b and #b.members==1 and dirty(b) and arg~="1" then answer(peer,"unsaved");return end
        leave(peer,"left")
    elseif action=="slots" then
        seen_for(peer,sf.player_info(peer))         -- the account this listing is read under
        local out,code,seen={"?","?","?","?"},"ok",{}
        for slot=1,4 do
            local d,ver,t=slot_read(peer,slot)
            if d==nil then code=ver;break end          -- login / unavailable: the account, not a slot
            out[slot]=d=="" and "-" or t and B.clean(t.title,32,"Untitled") or "!"
            seen[slot]=ver or false
        end
        c.seen=seen
        send(peer,"S|"..c.seq.."|"..code.."|"..out[1].."|"..out[2].."|"..out[3].."|"..out[4])
    elseif action=="create" or action=="join" or action=="load" then
        if b then
            -- already seated (a client that thinks it is in the lobby): put it back at its table
            send_board(peer,"seated");send_roster(b)
            if b.dsp then send_dsp(peer,b,"") end
            return
        end
        p.lobby=true
        if action=="join" then
            local t=boards[id]
            if arg~="" or not t then send_lobby(peer,t and "invalid" or "missing");return end
            if #t.members>=MAX_MEMBERS then send_lobby(peer,"table_full");return end
            if nseated>=MAX_SEATED then send_lobby(peer,"seats_full");return end
            seat(peer,t,t.open and "edit" or "view")
            send_board(peer,"joined");send_roster(t)
            if t.dsp then send_dsp(peer,t,"") end
            return
        end
        if nboards>=MAX_BOARDS then answer(peer,"tables_full");return end
        if nseated>=MAX_SEATED then answer(peer,"seats_full");return end
        if next_board>=LIMIT then answer(peer,"id_exhausted");return end
        if action=="create" then
            local t=title_arg(arg);if not t then answer(peer,"invalid");return end
            b=new_board(peer,t,"-",{},{})
            send_board(peer,"created");send_roster(b)
        else
            local slot=B.uint(arg,4)
            if not slot or slot<1 then answer(peer,"invalid");return end
            local d,why,t=slot_read(peer,slot)
            if d==nil then answer(peer,why);return end   -- login | unavailable
            if d=="" then answer(peer,"empty");return end
            if not t then answer(peer,"unreadable");return end
            b=new_board(peer,B.clean(t.title,32,"Untitled"),t.chart,t.entries,t.ids,t.labels=="aurebesh")
            send_board(peer,"loaded");send_roster(b)
        end
    elseif not b or id~=b.id then answer(peer,"not_member")
    else on_board(peer,p,b,action,arg,rev) end
end

return {
    connect=function(peer,name)
        -- Remembered only: a peer becomes a participant when its window first asks (lazy
        -- admission), so installers who never open Holo Table hold no place.
        if conn[peer] then return end
        conn[peer]={name=B.clean(name,20,"Player"),seq=0,tokens=BURST,t=sf.now(),seen={}}
    end,
    disconnect=function(peer)
        if peers[peer] then leave(peer,nil);peers[peer]=nil;npeers=npeers-1 end
        conn[peer]=nil
    end,
    shutdown=function() conn,peers,npeers,boards,nboards,nseated,held={},{},0,{},0,0,{} end,
    -- player.identity: a rename, login, logout or character switch (or a rank change, which
    -- leaves the name alone). Only a changed name that someone else shows sends anything.
    identity=function(peer)
        if conn[peer] then renamed(peer) end
    end,
    -- world.display: the host let go of a display this plugin showed on (removed, taken by a
    -- director, or its presenter walked away / left the room). Nothing is released back.
    display=function(h,reason)
        local b=held[h] and boards[held[h]]
        if not b or b.dsp~=h then held[h]=nil;return end
        dsp_drop(b,reason,false)
    end,
    message=function(peer,wire)
        local c=conn[peer]
        if not c then return end                   -- never connected: the host never delivers that
        local big=#wire>MAX_REQUEST
        -- Only the header is scanned (the scan stops at the 5th '|'); an oversized request is
        -- answered from its first 64 bytes and never parsed further.
        local f=B.split(big and string.sub(wire,1,64) or wire,124,6)
        if big then                                -- answered before admission: it holds no place
            local seq=B.uint(f[2],LIMIT)
            if seq and seq>c.seq then c.seq=seq end
            answer(peer,"too_large");return
        end
        local p=peers[peer]
        if not p then
            local seq=B.uint(f[2],LIMIT)
            -- a window closing that holds no place: nothing to release
            if f[1]=="HQ4" and f[5]=="bye" then
                if seq and seq>c.seq then c.seq=seq end
                answer(peer,"ok");return
            end
            p=admit(peer)
            if not p then
                -- every place is taken: answered, never queued; REFRESH asks again
                if seq and seq>c.seq then c.seq=seq end
                answer(peer,"server_full");return
            end
        end
        on_request(peer,p,f)
    end,
    tick=function()
        for _,id in ipairs(board_ids()) do send_marks(boards[id]) end
        if lobby_dirty then
            lobby_dirty=false
            local rows=lobby_rows()
            for peer,q in pairs(peers) do if q.lobby and not q.board then send_lobby(peer,"update",rows) end end
        end
    end
}
