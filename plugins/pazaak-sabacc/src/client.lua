-- Pazaak and Classic Sabacc table client, card message version 3 (PROTOCOL.md), drawn as a ui.scene
-- popup (codemp/game/sfp_scene.h; host chrome in codemp/cgame/sf_pluginscene.h).
--
-- The server owns every rule, card and clock. This script only turns the last view it was sent
-- into a picture, words every machine code for the player, and sends intent. It never trusts the
-- wire: every field is validated before it reaches a document, and a malformed reply is ignored.
--
-- Every document is valid by construction (an invalid one permanently fails the plugin): all text
-- passes through clean(), every number is an integer computed here, every rectangle is laid out
-- inside the panel, and emit() refuses to send a document over any limit (it shows a short fallback
-- instead). One sf.scene call per event; documents are joined pairwise (no quadratic building).
--
-- Coordinates are TENTHS of a virtual 640x480 unit, panel-local. The panel is 280 units wide,
-- anchored right; content starts at 48, the status line sits at h-46, the footer at h-32..h-8.

local W,PX,CW=2800,170,2460                  -- panel width, side inset, content width
local CARD_W,CARD_H,STEP=240,440,270          -- a card is 24 x 44 units, 3 units apart
local DW,DH,DSTEP=200,360,246                 -- the deck builder's cards: ten across the content width
local LIMIT=1000000000
-- Glyph advances (stock fontdat) for bytes 32..126, stored as 48 + advance: font 2 is ergoec,
-- font 3 is anewhope. Used to fit names and check that every row fits before it is drawn.
local ADV={[2]="656::><3669:5556::::::::::559:98=<;:<:9<<58;9>==:=;99<;?:::656:769:8:96::5695>::::676:9>:98595:",
    [3]="95:><=?599;;6959>7>==>>>?>66;;;>A?><?==>=68>:?>@>A?C?=?C>?<797?<5?><?==>=68>:?>@>A?<?=?D>?<777A"}
local SUIT_ART={"sb_sab","sb_stv","sb_flk","sb_con"}
local SUIT_TONE={"4FA3E0","E8C65A","B58AE0","5FD0B5"}
local FACE_ART={"fc_idiot","fc_queen","fc_endurance","fc_balance","fc_demise","fc_moderation","fc_evil","fc_star"}
local FACE_VALUE={0,-2,-8,-11,-13,-14,-15,-17}
-- One line under the emblem at the smallest scale: the two long names are shortened to fit a card.
local FACE_NAME={"The Idiot","Queen","Endurance","Balance","Demise","Moderation","Evil One","The Star"}
local PRESET_TEXT={balanced="One each of -5 to -1 and +1 to +5. Four are dealt to you.",
    positive="Two each of +1 to +5. Four are dealt to you.",negative="Two each of -1 to -5. Four are dealt to you."}
local ERRORS={
    server_full="The card tables are full. You will get a place as soon as one frees.",
    rate_limited="Too many requests at once. Wait a moment and try again.",
    no_deck="Build a custom deck first.",
    bad_deck="That deck has a card the game does not have.",
    deck_size="A custom deck needs exactly ten cards.",
    deck_copies="A deck may hold at most two of any one card.",
    deck_flips="A deck may hold at most two flip cards.",
    too_large="That request was too large to send.",
    protocol="This card tables plugin is out of date for this server.",
    invalid="The server did not understand that request.",
    busy="Leave your current table first.",
    no_slot="All eight tables are in use. Try again soon.",
    id_exhausted="No new tables can open until the server restarts.",
    no_table="That table is no longer there.",
    table_full="That table is full.",
    stale="The table moved on. Look again, then choose.",
    not_watching="You are not watching a table.",
    watching="Watchers cannot play at the table.",
    bad_preset="That side deck is not available.",
    no_opponent="Wait for an opponent to join first.",
    already_ready="You are already ready.",
    bad_action="That move is not allowed right now.",
    finished="The match is over.",
    not_your_turn="It is not your turn.",
    bad_card="That card cannot be played now.",
    bad_field="That card cannot be protected now.",
    bad_bet="That bet is not allowed right now."}
local NOTICES={
    opponent_left="Your opponent left. The table is open again.",
    host_left="The host left, so the table closed.",
    table_abandoned="Both players left, so the table closed.",
    table_expired="The table closed after a while without play.",
    table_inactive="Nobody continued in time, so the table closed.",
    deck_unsaved="Deck set, but it was not saved to your account."}
-- Revision-bound buttons: verb in the action id -> protocol action.
local GAME={["end"]="end",stand="stand",check="check",bet="bet",match="call_bet",fold="fold",draw="draw",
    hold="hold",call="call_hand",next="next",ready="ready"}

local seq,pending,pending_leave=0,0,false     -- last seq sent; seq awaiting its answer
local V                                       -- the last valid view (lobby or state)
local up,offline,keepmini=false,false,false   -- scene shown; sf.send failed; pushed lobby keeps the pill
local screen,mode,page="main",nil,1           -- main/rules/confirm/deck; nil/trade/lock or an armed flip card's index; lobby page
local draft,saving={},false                   -- the deck being built (sorted cards); a save awaits its answer
local kept                                    -- a draft the builder lost to its table (it closed or dealt)
local edits=0                                 -- builder edits since the last touch
local flash                                   -- {tone,text,hold,mark}: an error or notice in the status line
local EN={}                                   -- action ids enabled in the last document sent

-- ---------------------------------------------------------------- text and numbers
local function trim(s)
    local a,b=1,#s
    while a<=b and string.byte(s,a)==32 do a=a+1 end
    while b>=a and string.byte(s,b)==32 do b=b-1 end
    return string.sub(s,a,b)
end
-- A scene TEXT field: printable ASCII without | and ^, no leading/trailing space, 1..max bytes.
-- Returns nil when nothing usable is left. Input is examined for at most 128 bytes.
local function clean(s,max)
    if type(s)~="string" then return nil end
    local n=#s;if n>128 then s=string.sub(s,1,128);n=128 end
    local ok=n>=1 and n<=max and string.byte(s,1)~=32 and string.byte(s,n)~=32
    if ok then for i=1,n do local b=string.byte(s,i);if b<32 or b>126 or b==124 or b==94 then ok=false;break end end end
    if ok then return s end
    local out=""
    for i=1,n do
        local b=string.byte(s,i)
        if b>=32 and b<=126 and b~=124 and b~=94 and not (b==32 and (out=="" or string.byte(out,#out)==32)) then out=out..string.char(b) end
    end
    if #out>max then out=string.sub(out,1,max) end
    out=trim(out)
    if out=="" then return nil end
    return out
end
local function cut(s,n) if #s>n then return trim(string.sub(s,1,n)) end;return s end
-- Width of s in tenths of a unit at font 2/3, scale percent (rounded up, like the renderer).
local function width(s,font,scale)
    local a,n=ADV[font],0
    for i=1,#s do local b=string.byte(s,i);if b>=32 and b<=126 then n=n+string.byte(a,b-31)-48 end end
    return (n*scale+9)//10
end
-- s, shortened with "..." until it is at most maxw tenths wide.
local function fit(s,font,scale,maxw)
    if width(s,font,scale)<=maxw then return s end
    local a,dots,n,keep=ADV[font],width("...",font,scale),0,0
    for i=1,#s do
        local b=string.byte(s,i);n=n+string.byte(a,b-31)-48
        if (n*scale+9)//10+dots>maxw then break end
        keep=i
    end
    local r=trim(string.sub(s,1,keep))
    return r.."..."
end
local function signed(n) return n>0 and "+"..n or tostring(n) end
local function int(s,lo,hi)
    if type(s)~="string" then return nil end
    local neg=string.sub(s,1,1)=="-"
    local n=C.uint(neg and string.sub(s,2) or s,1000000)
    if not n or (neg and n==0) then return nil end
    if neg then n=-n end
    if n<lo or n>hi then return nil end
    return n
end
local function word(s,max) -- [a-z_]{1,max}
    if type(s)~="string" or #s<1 or #s>max then return nil end
    for i=1,#s do local b=string.byte(s,i);if not ((b>=97 and b<=122) or b==95) then return nil end end
    return s
end
-- Comma list of integers lo..hi, at most max entries ("" = empty list). nil if malformed.
local function list(s,lo,hi,max)
    if type(s)~="string" then return nil end
    if s=="" then return {} end
    if #s>max*4 then return nil end
    local out={}
    for _,p in ipairs(C.split(s,",")) do
        local v=int(p,lo,hi);if not v or #out>=max then return nil end
        out[#out+1]=v
    end
    return out
end
-- Pazaak cards: a board (main cards 1..10, a side card "s" + its value, a flip card "f" + its
-- played value; returns the values, the set of flip positions and the set of side positions, a
-- flip included) or a hand (side cards and "f1".."f6").
local function pz_list(s,hand)
    if type(s)~="string" or #s>40 then return nil end
    local out,flip,side={},{},{}
    if s=="" then return out,flip,side end
    for i,p in ipairs(C.split(s,",")) do
        local v,head=nil,string.sub(p,1,1)
        if hand then v=C.card(p)
        elseif head=="f" or head=="s" then v=int(string.sub(p,2),-6,6);flip[i]=head=="f" or nil;side[i]=true
        else v=int(p,-6,10);side[i]=v and v<0 or nil end
        if not v or v==0 or i>(hand and 4 or 9) then return nil end
        out[i]=v
    end
    return out,flip,side
end
local function card_value(id) if id<=60 then return (id-1)%15+1 end;return FACE_VALUE[(id-61)%8+1] end
local function hand_total(h) local t=0;for _,id in ipairs(h) do t=t+card_value(id) end;return t end
-- RULES.md showdown rank: 3 Idiot's Array, 2 Pure Sabacc, 1 valid, 0 bomb.
local function rank(h)
    local t=hand_total(h)
    if #h==3 then
        local seen={};for _,id in ipairs(h) do seen[card_value(id)]=true end
        if seen[0] and seen[2] and seen[3] then return 3,t end
    end
    if t==0 or t>23 or t<-23 then return 0,t end
    return (t==23 or t==-23) and 2 or 1,t
end

-- ---------------------------------------------------------------- parsing the wire
local function bit(f,k) local v=f[k];if v=="0" then return false elseif v=="1" then return true end end
local function uint(f,k,max) return C.uint(f[k] or "",max) end
local function name(s) return clean(s,24) or "Player" end

local function parse_lobby(f)
    local v={kind="lobby",tables={}}
    for slot=1,8 do
        local r=f["table_"..slot]
        if r then
            if #r>160 then return nil end
            local p=C.split(r,",")
            if #p~=10 then return nil end
            local t={id=C.uint(p[1],LIMIT),kind=p[2],open=p[3]=="open",n1=clean(p[4],24),n2=clean(p[5],24),
                d1=C.uint(p[6],LIMIT),d2=C.uint(p[7],LIMIT),d3=C.uint(p[8],LIMIT),watchers=C.uint(p[9],8),timed=p[10]=="1"}
            if not t.id or t.id<1 or (t.kind~="pazaak" and t.kind~="sabacc") or (p[3]~="open" and p[3]~="play")
                or not t.d1 or not t.d2 or not t.d3 or not t.watchers or (p[10]~="0" and p[10]~="1") then return nil end
            t.n1=t.n1 or "Player"
            v.tables[#v.tables+1]=t
        end
    end
    return v
end

local function parse_state(f)
    local v={kind="state",id=uint(f,"id",LIMIT),revision=uint(f,"revision",LIMIT),game=f.game,
        names={name(f.name1),clean(f.name2,24)},present={bit(f,"present1"),bit(f,"present2")},
        watchers=uint(f,"watchers",8),remaining=uint(f,"remaining",LIMIT),limit=uint(f,"limit",LIMIT),
        phase=f.phase,turn=uint(f,"turn",2),ready={bit(f,"ready1"),bit(f,"ready2")},seat=uint(f,"seat",2),timed=bit(f,"timed")}
    if not v.id or not v.revision or (v.game~="pazaak" and v.game~="sabacc") or v.present[1]==nil or v.present[2]==nil
        or not v.watchers or not v.remaining or not v.limit or not v.turn or v.ready[1]==nil or v.ready[2]==nil or not v.seat
        or v.timed==nil then return nil end
    local ph=v.phase
    if ph~="waiting" and ph~="between" and ph~="finished" and not (ph=="play") and not (ph=="bet" and v.game=="sabacc") then return nil end
    if v.limit>3600 then v.limit=3600 end
    if v.remaining>v.limit then v.remaining=v.limit end
    if ph=="waiting" then
        if v.game=="pazaak" and v.seat>0 then
            v.preset,v.account=f.preset,bit(f,"account")
            if (not PRESET_TEXT[v.preset] and v.preset~="custom") or v.account==nil then return nil end
            if f.custom~="" then v.custom=C.parse_deck(f.custom);if not v.custom then return nil end end
        end
        return v
    end
    v.round,v.winner,v.match,v.reason=uint(f,"round",LIMIT),uint(f,"winner",2),uint(f,"match",2),f.reason
    v.wins={uint(f,"wins1",LIMIT),uint(f,"wins2",LIMIT)}
    if not v.round or not v.winner or not v.match or not v.wins[1] or not v.wins[2] then return nil end
    if v.reason~="" and not word(v.reason,16) then return nil end
    if v.game=="pazaak" then
        v.board,v.flip,v.sides={},{},{}
        for s=1,2 do v.board[s],v.flip[s],v.sides[s]=pz_list(f["board"..s]) end
        v.total={int(f.total1,-200,200),int(f.total2,-200,200)}
        v.stand={bit(f,"stand1"),bit(f,"stand2")}
        v.side={uint(f,"side1",4),uint(f,"side2",4)}
        v.used=bit(f,"used")
        for s=1,2 do if not v.board[s] or not v.total[s] or v.stand[s]==nil or not v.side[s] then return nil end end
        if v.used==nil then return nil end
        if v.seat>0 then v.hand=pz_list(f.hand,true);if not v.hand then return nil end end
        return v
    end
    v.handno,v.lead=uint(f,"handno",5),uint(f,"lead",2)
    v.chips={uint(f,"chips1",200),uint(f,"chips2",200)}
    v.pot,v.sabacc_pot,v.bet=uint(f,"pot",200),uint(f,"sabacc_pot",200),uint(f,"bet",2)
    v.bettor,v.caller=uint(f,"bettor",2),uint(f,"caller",2)
    v.count={uint(f,"count1",9),uint(f,"count2",9)}
    v.lock={uint(f,"lock1",9),uint(f,"lock2",9)}
    v.field={uint(f,"field1",76),uint(f,"field2",76)}
    v.fieldused,v.shifted,v.reveal=bit(f,"fieldused"),bit(f,"shifted"),bit(f,"reveal")
    v.dice=list(f.dice,0,6,2)
    if not v.handno or not v.lead or not v.chips[1] or not v.chips[2] or not v.pot or not v.sabacc_pot or not v.bet
        or not v.bettor or not v.caller or v.fieldused==nil or v.shifted==nil or v.reveal==nil or not v.dice or #v.dice~=2 then return nil end
    for s=1,2 do
        if not v.count[s] or not v.lock[s] or not v.field[s] or v.lock[s]>v.count[s] then return nil end
        if v.lock[s]>0 and v.field[s]<1 then return nil end
    end
    if v.reveal then
        v.shown={list(f.hand1,1,76,9),list(f.hand2,1,76,9)}
        if not v.shown[1] or not v.shown[2] then return nil end
    end
    if v.seat>0 then
        v.hand=list(f.hand,1,76,9)
        if not v.hand or #v.hand~=v.count[v.seat] then return nil end
    end
    return v
end

-- ---------------------------------------------------------------- document building
local D,NE,NL,NS,H={},0,0,0,0
local function add(s) D[#D+1]=s end
local function begin(h,title,sub)
    D={"SCN1","panel|"..W.."|"..h.."|r","title|"..title};EN={};NE,NL,NS,H=0,0,0,h
    local s=clean(sub,96);if s then add("sub|"..fit(s,2,60,CW)) end
end
local function spr(k,x,y,w,h,art,tone,act,fl)
    if act~="" and fl~="d" and fl~="hd" then EN[act]=true end
    NE=NE+1;add("spr|"..k.."|"..x.."|"..y.."|"..w.."|"..h.."|"..art.."|"..tone.."|"..act.."|"..fl)
end
local function txt(k,x,y,w,al,font,sc,tone,s)
    local t=clean(s,96);if not t then return end
    NE=NE+1;add("txt|"..k.."|"..x.."|"..y.."|"..w.."|"..al.."|"..font.."|"..sc.."|"..tone.."|"..t)
end
local function line(x,y,w,h) NL=NL+1;add("line|"..x.."|"..y.."|"..w.."|"..h) end
local function st(font,sc,tone,s) local t=clean(s,96);if t then NS=NS+1;add("seg|t|"..font.."|"..sc.."|"..tone.."|"..t) end end
local function ss(art,w,h,tone) NS=NS+1;add("seg|s|"..art.."|"..w.."|"..h.."|"..tone) end
local function sg(w) NS=NS+1;add("seg|g|"..w) end
local function sfill(tone) NS=NS+1;add("seg|f|"..tone) end
local function sb(act,style,on,label)
    if on then EN[act]=true end
    NS=NS+1;add("seg|b|"..act.."|"..style.."|"..(on and "1" or "0").."|"..(clean(label,24) or "OK"))
end
-- A request button: enabled only while nothing is outstanding.
local function rb(act,style,on,label) sb(act,style,on and pending==0,label) end
local function status(tone,text)
    if flash then tone,text=flash.tone,flash.text end
    local t=clean(text,96);if t then add("status|"..tone.."|"..fit(t,2,60,CW)) end
end
local function mini(tone,big,text) local t=clean(text,24);if t then add("mini|"..tone.."|"..big.."|"..t) end end
-- A footer button line: left buttons, a transparent spacer, right buttons. {act,style,on,label,request}
local function footer(left,right)
    line(100,H-320,2600,240)
    for _,b in ipairs(left) do if b[5] then rb(b[1],b[2],b[3],b[4]) else sb(b[1],b[2],b[3],b[4]) end end
    if right[1] then sfill("00000000") end
    for _,b in ipairs(right) do if b[5] then rb(b[1],b[2],b[3],b[4]) else sb(b[1],b[2],b[3],b[4]) end end
end
-- Join D pairwise with "\n": O(n log n) bytes copied instead of O(n^2).
local function emit()
    local t,n=D,#D
    while n>1 do
        local j=0
        for i=1,n,2 do j=j+1;local b=t[i+1];t[j]=b and t[i].."\n"..b or t[i] end
        for i=j+1,n do t[i]=nil end
        n=j
    end
    local doc=t[1]
    if #doc>8192 or NE>128 or NL>16 or NS>96 then
        EN={["host_close"]=true}
        doc="SCN1\npanel|2800|1200|r\ntitle|CARD TABLES\nstatus|bad|This table cannot be shown. Close and reopen it."
    end
    return doc
end

-- ---------------------------------------------------------------- shared pieces
local function bw(s) return width(s,2,75)+120 end   -- a seg|b button's width (label + hover plate)
local function hair(y) line(PX,y,CW,40);sfill("CCD1E038") end   -- a thin neutral divider
-- A Pazaak side card c (a number, or "f<n>" a flip card): its face and its label.
local function side_face(c)
    if type(c)=="string" then return "pz_flip","+/-"..string.sub(c,2) end
    return c<0 and "pz_minus" or "pz_plus",signed(c)
end
-- A Pazaak card w x h tenths: the face, and the numeral (font 3) scaled with the card and shrunk
-- until it fits inside it; dimmed with the card.
local function pz_draw(k,x,y,w,h,art,label,act,fl)
    spr(k,x,y,w,h,art,"text",act or "",fl or "")
    local sc=w*80//CARD_W
    while width(label,3,sc)>w-20 do sc=sc-5 end
    txt(k,x,y+h*152//CARD_H,w,"c",3,sc,fl=="d" and "FFFFFF66" or "text",label)
end
local function nm(seat) return V.names[seat] or "Player" end
local function own(seat) return V.seat>0 and seat==V.seat end
-- "You take" / "Revan takes": subject + verb for a seat.
-- A name inside a sentence: at most 65 units at the status scale, so two fit in one line.
local function short(seat) return fit(nm(seat),2,60,650) end
local function sv(seat,you,they) if own(seat) then return "You "..you end;return short(seat).." "..they end
local function rev(verb) return verb.."_"..V.revision end
-- The turn clock at the right end of a rail at y: a bar the host counts down in real time. No m:ss
-- text: the host cannot count a text down, and a frozen time beside a moving bar reads as a fault.
-- Returns the width the rail line may use.
local function clock(y)
    local lim,rem=V.limit,V.remaining
    if lim<1 then return CW end
    NE=NE+1
    add("bar|2070|"..(y+40).."|560|60|"..(rem*10).."|"..(lim*10).."|1")
    return 2030-PX
end
local function clock_label()
    local ph=V.phase
    if ph=="waiting" or ph=="finished" then return "TABLE CLOSES" end
    if V.limit<1 then return "NO CLOCK" end   -- a table without a clock: no bar is drawn either
    return ph=="between" and "READY CLOCK" or "TURN CLOCK"
end
-- A rail: accent label, a hairline, the clock's name, then the clock itself.
local function clock_rail(y,label)
    local w=clock(y)
    line(PX,y,w,140);st(2,55,"accent",label)
    sfill("accent");st(2,50,"muted",clock_label())
end
local function result_sentence()
    local w,r=V.winner,V.reason
    local l=w>0 and 3-w or 0
    if r=="left" then return sv(l,"left the table.","left the table.")
    elseif r=="disconnect" then return sv(l,"disconnected.","disconnected.")
    elseif r=="turn_timeout" then return sv(l,"ran out of time.","ran out of time.")
    elseif r=="ready_timeout" then return sv(l,"did not continue in time.","did not continue in time.") end
    if V.game=="pazaak" then
        local a,b=V.total[w>0 and w or 1],V.total[l>0 and l or 2]
        if r=="nine" then return sv(w,"fill nine cards and take the set.","fills nine cards and takes the set.")
        elseif r=="bust" then return sv(l,"bust","busts").." on "..V.total[l]..". "..sv(w,"take the set.","takes the set.")
        elseif r=="tie" or w==0 then return "The set is tied at "..V.total[1].."."
        elseif r=="higher" then return sv(w,"take the set, ","takes the set, ")..a.." to "..b.."." end
        return "The set is over."
    end
    if r=="fold" then return sv(l,"folded. ","folded. ")..sv(w,"take the hand pot.","takes the hand pot.") end
    local head=r=="call" and "Called hand. " or "Showdown. "
    if V.shown then
        local r1,r2=rank(V.shown[1]),rank(V.shown[2])
        if r1==0 and r2==0 then return head.."Both hands bomb, so the pot rolls over." end
        if w==0 then return head.."The hands tie and the pot is split." end
        local k,t=rank(V.shown[w])
        local what=k==3 and "an Idiot's Array" or k==2 and "Pure Sabacc" or signed(t)
        return head..sv(w,"win with ","wins with ")..what.."."
    end
    if w==0 then return head.."The pot is split." end
    return head..sv(w,"win the hand.","wins the hand.")
end
local function match_sentence()
    local m=V.match
    if V.game=="pazaak" then
        if m==0 then return "The match is over." end
        local r=V.reason
        if r=="left" or r=="disconnect" or r=="turn_timeout" or r=="ready_timeout" then return sv(m,"win the match.","wins the match.") end
        return sv(m,"win the match, ","wins the match, ")..V.wins[m].." sets to "..V.wins[3-m].."."
    end
    if m==0 then return "The match is tied on "..V.chips[1].." chips each." end
    return sv(m,"win the match with ","wins the match with ")..V.chips[m].." chips to "..V.chips[3-m].."."
end
local function minis()
    if not V or V.kind~="state" then return end
    local pz=V.game=="pazaak"
    mini("accent",1,pz and "PAZAAK" or "SABACC")
    local ph,s=V.phase,V.seat
    if ph=="play" or ph=="bet" then
        if own(V.turn) then mini("notice",0,"Your turn") else mini("muted",0,cut(nm(V.turn),17).."'s turn") end
    elseif ph=="between" then mini("muted",0,pz and "Set over" or "Hand over")
    elseif ph=="finished" then mini("muted",0,"Match over")
    else mini("muted",0,V.names[2] and "Getting ready" or "Waiting") end
    if ph=="waiting" then return end
    local a,b=1,2
    if s>0 then a,b=s,3-s end
    local function value(seat) return pz and V.total[seat] or V.chips[seat] end
    mini("text",0,(s>0 and "You" or cut(nm(a),16)).." "..value(a))
    mini("text",0,cut(nm(b),16).." "..value(b))
end
local function leave_buttons(right)
    local ph=V.phase
    if V.seat==0 then right[#right+1]={"unwatch","m",true,"STOP WATCHING",true}
    elseif ph=="finished" or ph=="waiting" then right[#right+1]={"leave","m",true,ph=="waiting" and "LEAVE" or "LEAVE TABLE",true}
    else right[#right+1]={"forfeit","m",true,"FORFEIT"} end
    right[#right+1]={"host_minimize","m",true,"MINIMISE"}
    return right
end
local function confirm_footer()
    footer({{"keep","p",true,"KEEP PLAYING"}},{{"leave","m",true,"FORFEIT AND LEAVE",true}})
end

-- ---------------------------------------------------------------- the lobby
local KIND={pazaak="Pazaak",sabacc="Classic Sabacc"}
local ROWS=4
local function lobby_doc()
    begin(2540,"CARD TABLES","Play another player. Chips stay inside the match.")
    local tables=V and V.kind=="lobby" and V.tables or nil
    line(PX,480,CW,240);st(2,50,"muted","OPEN A TABLE");sfill("00000000")
    rb("create_pazaak","p",true,"PAZAAK");sg(40);rb("create_sabacc","p",true,"CLASSIC SABACC")
    hair(780)
    local n=tables and #tables or 0
    local pages=n>0 and (n+ROWS-1)//ROWS or 1
    if page>pages then page=pages end   -- a pushed lobby can remove tables under the open page
    line(PX,850,CW,140);st(2,50,"muted","TABLES");sfill("00000000")
    st(2,50,"muted",not tables and "CHECKING" or n.." OF 8 IN USE"..(pages>1 and ", PAGE "..page.." OF "..pages or ""))
    if n==0 then
        txt("",PX,1050,CW,"l",2,55,"muted",tables and "No tables yet. Open one above." or "Looking for tables.")
    end
    for i=(page-1)*ROWS+1,(page*ROWS<n and page*ROWS or n) do
        local t,y=tables[i],1030+((i-1)%ROWS)*270
        -- A table without a clock carries a tag at the end of its names line (the detail line is
        -- already full at its widest). An open table reads as a table, not as a player list.
        local room=t.timed and 1900 or 1900-width("NO CLOCK",2,46)-60
        local who=fit(t.n1,2,62,room-width("'s table",2,62)).."'s table"
        if not t.open then
            local a,b=t.n1,t.n2 or "Player"
            if width(a.." vs "..b,2,62)>1700 then a,b=fit(a,2,62,820),fit(b,2,62,820) end
            who=a.." vs "..b
        end
        local detail
        if t.open then detail="Waiting for an opponent"
        elseif t.d1==0 then detail="Getting ready"
        elseif t.kind=="pazaak" then detail="Set "..t.d1..", "..t.d2.." to "..t.d3
        else detail="Hand "..t.d1.." of 5, "..t.d2.." to "..t.d3 end
        if t.watchers>0 then detail=detail..", "..t.watchers.." watching" end
        txt("",PX,y,room,"l",2,62,"text",fit(who,2,62,room))
        if not t.timed then txt("",PX,y+15,1900,"r",2,46,"muted","NO CLOCK") end
        txt("",PX,y+130,1900,"l",2,46,"muted",fit(KIND[t.kind]..". "..detail,2,46,1900))
        line(1900,y,800,240);sfill("00000000")
        if t.open then rb("join_"..t.id,"p",true,"JOIN") else rb("watch_"..t.id,"p",t.watchers<8,"WATCH") end
    end
    status("muted",n>0 and "Join an open table or watch a match." or "Open a table and wait for a player to join.")
    if keepmini then mini("accent",1,"CARD TABLES");mini("muted",0,"Back in the lobby") end
    local right={}
    if pages>1 then right[1]={"more","m",true,"NEXT PAGE"} end
    right[#right+1]={"host_close","m",true,"CLOSE"}
    footer({{"rules","m",true,"RULES"}},right)
    return emit()
end

local function offline_doc()
    begin(1500,"CARD TABLES","Pazaak and Classic Sabacc")
    txt("",PX,520,CW,"l",2,60,"text","The card tables are not available here.")
    txt("",PX,680,CW,"l",2,50,"field","This server does not run the card tables plugin,")
    txt("",PX,800,CW,"l",2,50,"field","or it is still connecting. Try again in a moment.")
    status("bad","No connection to the card tables.")
    footer({{"retry","p",true,"TRY AGAIN"}},{{"host_close","m",true,"CLOSE"}})
    return emit()
end

local RULES_TEXT={
    {"accent","PAZAAK"},
    {"field","Get closer to 20 than your opponent without going over."},
    {"field","A card is drawn for you each turn. You may play one"},
    {"field","side card, then end your turn or stand."},
    {"field","Your four side cards last the whole match."},
    {"field","Build your own deck: a flip card is + or - as you play it."},
    {"field","Nine cards without busting wins the set. First to three."},
    {"accent","CLASSIC SABACC"},
    {"field","Aim for +23 or -23. The Idiot's Array (0, +2, +3) beats all."},
    {"field","Each round: check or bet 2, then draw, exchange, hold"},
    {"field","or fold. Protect one card with your interference field."},
    {"field","Doubles on the dice redeal every unprotected card."},
    {"field","From round 4 you may call. Five hands make a match."},
    {"accent","AT THE TABLE"},
    {"field","Turns last 90 seconds unless the table has no clock."},
    {"field","Leaving a match forfeits it. Up to eight others may watch."}}
local function rules_doc()
    begin(3140,"RULES","Pazaak and Classic Sabacc at a glance.")
    for i,r in ipairs(RULES_TEXT) do
        txt("",PX,400+i*140,CW,"l",2,r[1]=="accent" and 55 or 50,r[1],r[2])
    end
    minis()
    footer({{"back","p",true,"BACK"}},{{"host_close","m",true,"CLOSE"}})
    return emit()
end

-- ---------------------------------------------------------------- a table before the deal
-- One choice row: a muted label, then up to two options right-aligned in two fixed columns (wide
-- enough for every option, so the rows line up). Only the selected option has a pip and the
-- primary style. opts: {action, label, selected}; a row without actions (a watcher's) is text.
local COL1,COL2=60+bw("90 SECONDS"),60+bw("NO CLOCK")
local function choices(y,label,opts)
    line(PX,y,CW,240)
    if label then st(2,50,"muted",label) end
    sfill("00000000")
    for i,o in ipairs(opts) do
        if not o[1] then st(2,62,"text",o[2]);return end
        if i>1 then sg(40) end
        if o[3] then ss("pip_on",50,50,"accent");sg(10) else sg(60) end
        rb(o[1],o[3] and "p" or "m",true,o[2])
        local pad=(i==1 and COL1 or COL2)-60-bw(o[2]);if pad>0 then sg(pad) end
    end
end
-- A deck as the setup screen lists it: "+2 +3 -4 +/-1".
local function deck_text(d) local s="";for _,c in ipairs(d) do local _,l=side_face(c);s=s..(s=="" and "" or " ")..l end;return s end
local function waiting_doc()
    local pz,s=V.game=="pazaak",V.seat
    local deck=pz and s>0
    local y=deck and 1620 or 950           -- the TURN CLOCK row
    begin(y+960,pz and "PAZAAK" or "CLASSIC SABACC",
        (s==0 and "Watching. " or "")..(pz and "First to three sets wins the match." or "Five hands. Aim for +23 or -23."))
    for seat=1,2 do
        local ny=290+seat*200
        if V.names[seat] then
            txt("",PX,ny,1850,"l",2,75,"text",fit(V.names[seat],2,75,1400)..(own(seat) and " (you)" or ""))
            if V.ready[seat] then txt("",2030,ny+20,600,"r",2,55,"notice","READY") end
        else
            txt("",PX,ny,1800,"l",2,75,"muted","Waiting for an opponent")
        end
    end
    hair(880)
    if deck then
        local function o(p,label) return {"pre_"..p.."_"..V.revision,label,V.preset==p} end
        choices(950,"SIDE DECK",{o("balanced","BALANCED"),o("positive","POSITIVE")})
        choices(1170,nil,{o("negative","NEGATIVE"),o("custom","CUSTOM")})
        -- the one help line: the chosen preset described, or the custom deck's ten cards
        line(PX,1410,CW,200)
        if V.preset=="custom" then
            st(2,48,"field",V.custom and deck_text(V.custom) or "No custom deck yet.");sfill("00000000")
            sb("edit","m",true,V.custom and "EDIT DECK" or "BUILD DECK")
        else sfill("00000000");st(2,48,"field",PRESET_TEXT[V.preset]) end
    end
    local on,off=V.timed,not V.timed
    if s>0 then choices(y,"TURN CLOCK",{{"clock_on_"..V.revision,"90 SECONDS",on},{"clock_off_"..V.revision,"NO CLOCK",off}})
    else choices(y,"TURN CLOCK",{{nil,on and "90 SECONDS" or "NO CLOCK"}}) end
    hair(y+260)
    -- the idle close, on its own quiet row at the bottom
    txt("",PX,y+340,1850,"l",2,50,"muted","TABLE CLOSES IF IDLE");clock(y+310)
    local text
    if s==0 then text=V.names[2] and "Both players must choose Ready to deal." or "Waiting for a second player."
    elseif not V.names[2] then text="Waiting for an opponent to join."
    elseif V.ready[s] then text="You are ready. Waiting for "..short(3-s).."."
    elseif V.ready[3-s] then text=short(3-s).." is ready. Choose Ready to deal."
    else text=pz and "Choose a side deck, then Ready." or "Choose Ready when you are set." end
    status(s>0 and V.names[2] and not V.ready[s] and "notice" or "muted",text)
    minis()
    if screen=="confirm" then screen="main" end
    local left={}
    if s>0 then left[1]={rev("ready"),"p",V.names[2]~=nil and not V.ready[s],"READY",true} end
    footer(left,leave_buttons({{"rules","m",true,"RULES"}}))
    return emit()
end

-- ---------------------------------------------------------------- the side deck builder
-- Client-side only until SAVE DECK: the ten slots on top (a click removes the card), the eighteen
-- cards below in three rows (a click adds one copy; a card is dimmed when two are held, both flips
-- are used, or the deck is full). The server checks the deck again when it is saved.
local function deck_doc()
    local n,held,flips=#draft,{},0
    for _,c in ipairs(draft) do local k=C.rank(c);held[k]=(held[k] or 0)+1;if k>12 then flips=flips+1 end end
    begin(2800,"SIDE DECK","Pick ten cards. Four are dealt to you each match.")
    -- the table's idle clock stays in sight: building counts as activity, sitting still does not
    line(PX,480,clock(480),140);st(2,50,"muted","YOUR DECK");sg(60);st(2,50,n==10 and "notice" or "muted",n.." OF 10")
    sfill("00000000");st(2,50,"muted","TABLE CLOSES IF IDLE")
    for i=1,10 do
        local x=PX+(i-1)*DSTEP
        if draft[i] then local a,l=side_face(draft[i]);pz_draw("d"..i,x,650,DW,DH,a,l,"del_"..i,"h")
        else spr("",x,650,DW,DH,"card_slot","CCD1E038","","") end
    end
    hair(1060)
    for r=1,3 do
        local y=1130+(r-1)*400
        txt("",PX,y+120,900,"l",2,50,"muted",({"PLUS","MINUS","FLIP"})[r])
        if r==3 then txt("",PX,y+200,900,"l",2,50,flips>1 and "notice" or "muted",flips.." OF 2") end
        for v=1,6 do
            local k=(r-1)*6+v;local a,l=side_face(C.of_rank(k));local h=held[k] or 0
            local off=h>1 or n>9 or (r==3 and flips>1)
            local x=PX+CW-DW-(6-v)*DSTEP
            pz_draw("q"..k,x,y,DW,DH,a,l,off and "" or "add_"..k,off and "d" or "h")
            if h>0 then txt("q"..k,x,y+DH-80,DW,"c",2,45,"notice","x"..h) end
        end
    end
    -- each of these fits the status line (CW at scale 60) whole
    local t=n==10 and "Deck complete." or "Add "..(10-n).." more"..(V.account and " card"..(n==9 and "" or "s") or "").."."
    if not V.account then t=t.." Not logged in: kept until you leave."
    elseif n<10 then t=t.." Click a deck card to remove it."
    else t=t.." Save it, or click a card to swap it." end
    status(n==10 and "notice" or "muted",t)
    minis()
    footer({{"save","p",n==10 and not saving,"SAVE DECK",true}},{{"empty","m",n>0,"CLEAR"},{"back","m",true,"BACK"}})
    return emit()
end

-- ---------------------------------------------------------------- Pazaak
local function pz_card(k,x,y,art,label,act,fl) pz_draw(k,x,y,CARD_W,CARD_H,art,label,act,fl) end
-- A board: main cards, side cards (the plus / minus face) and flip cards (the flip face, with the
-- sign that was chosen), so everyone can see what was played.
local function pz_board(y,seat)
    local b,f,sd=V.board[seat],V.flip[seat],V.sides[seat]
    for i=1,9 do
        local x,v=PX+(i-1)*STEP,b[i]
        if v then
            local side=sd[i]
            pz_card((seat==1 and "a" or "b")..i,x,y,f[i] and "pz_flip" or side and side_face(v) or "pz_main",side and signed(v) or tostring(v))
        else spr("",x,y,CARD_W,CARD_H,"card_slot","CCD1E038","","") end
    end
end
local function pz_rail(y,seat,label)
    local playing=V.phase=="play"
    local total=V.total[seat]
    local flag=V.stand[seat] and "STANDING" or (not V.present[seat] and "LEFT") or (playing and V.turn==seat and not label and "TO PLAY") or nil
    local backs=label and 0 or V.side[seat]
    local right=width("TOTAL",2,50)+40+width(tostring(total),3,80)+60+backs*75
    local left=3*50+2*15+60+(flag and 60+width(flag,2,50) or 0)
    line(PX,y,CW,140)
    if label then st(2,55,"accent",label)
    else st(2,70,playing and V.turn==seat and "notice" or "text",fit(nm(seat),2,70,CW-right-left-80)) end
    sg(60)
    for i=1,3 do if i>1 then sg(15) end;ss(V.wins[seat]>=i and "pip_on" or "pip_off",50,50,"accent") end
    if flag then sg(60);st(2,50,flag=="LEFT" and "muted" or "notice",flag) end
    sfill("accent")
    for i=1,backs do ss("card_back",60,90,"accent");sg(15) end
    if backs>0 then sg(45) end
    st(2,50,"muted","TOTAL");sg(40)
    st(3,80,total>20 and "bad" or (total==20 and "notice" or "text"),tostring(total))
end
local function pazaak_doc()
    local s,ph=V.seat,V.phase
    local top,bot=1,2
    if s>0 then top,bot=3-s,s end
    local myturn=s>0 and ph=="play" and V.turn==s
    local h=s>0 and 2880 or 2440
    local sub
    if ph=="finished" then sub=result_sentence()
    elseif s==0 then sub=(V.watchers>1 and "Watching with "..(V.watchers-1).." other"..(V.watchers>2 and "s" or "").."." or "Watching.").." Set "..V.round..", first to three."
    else sub="Set "..V.round..". First to three sets wins the match." end
    begin(h,"PAZAAK",sub)
    pz_rail(480,top,nil);pz_board(640,top)
    pz_rail(1130,bot,s>0 and "YOUR BOARD" or nil);pz_board(1290,bot)
    local text,tone="",(myturn and "notice" or "muted")
    if s>0 then
        clock_rail(1780,"YOUR SIDE CARDS")
        local can=myturn and not V.used and #V.board[s]<9 and screen=="main"
        if not can then mode=nil end
        for i=1,4 do
            local c,x=V.hand[i],PX+(i-1)*STEP
            if c then
                local on,a,l=can and pending==0,side_face(c)
                local act,fl=on and "side"..i.."_"..V.revision or "",on and "h" or (can and "" or "d")
                -- an armed flip card is lifted and ringed (a click puts it back); the others wait
                if mode then if mode==i then act,fl="cancel","" else act,fl="","d" end end
                pz_card("h"..i,x,mode==i and 1880 or 1940,a,l,act,fl)
                if mode==i then spr("h"..i,x-15,1860,270,480,"field_ring","notice","","") end
            else spr("",x,1940,CARD_W,CARD_H,"card_slot","CCD1E038","","") end
        end
        if screen=="confirm" then
            -- nothing beside the hand while a forfeit is being confirmed
        elseif ph=="play" and mode then
            -- PLAY +N / PLAY -N and CANCEL do not fit one line beside the hand: two lines
            local n=string.sub(V.hand[mode],2)
            line(1250,1960,1450,240);sfill("00000000")
            rb("flip_"..mode.."_p_"..V.revision,"p",true,"PLAY +"..n);sg(40);rb("flip_"..mode.."_m_"..V.revision,"p",true,"PLAY -"..n)
            line(1250,2180,1450,240);sfill("00000000");sb("cancel","m",true,"CANCEL")
        elseif ph=="play" then
            line(1250,2040,1450,240);sfill("00000000")
            rb(rev("end"),"p",myturn,"END TURN");rb(rev("stand"),"p",myturn,"STAND")
        elseif ph=="between" then
            line(1250,2040,1450,240);sfill("00000000")
            rb(rev("next"),"p",not V.ready[s],"NEXT SET")
        end
    else
        clock_rail(1780,"WATCHING")
    end
    if ph=="play" then
        local op=3-V.turn
        if myturn then
            if mode then local n=string.sub(V.hand[mode],2);text="Play the flip card as +"..n.." or as -"..n.."."
            elseif V.used then text="Side card played. End your turn or stand."
            elseif V.stand[op] then text="Your turn. "..short(op).." stands on "..V.total[op].."."
            else text="Your turn. Play a side card, end your turn or stand." end
        else
            text=short(V.turn).." to play."
            if s>0 and V.stand[s] then text="You stand on "..V.total[s]..". "..text end
        end
    elseif ph=="between" then
        text=result_sentence()
        if s>0 then
            if V.ready[s] then text=text.." Waiting for "..short(3-s).."." elseif V.ready[3-s] then text=text.." "..short(3-s).." is ready." end
        end
        tone="notice"
    else text=match_sentence();tone="notice" end
    if screen=="confirm" then text,tone="Leaving now forfeits the match. Are you sure?","bad" end
    status(tone,cut(text,96))
    minis()
    if screen=="confirm" then confirm_footer() else footer({},leave_buttons({})) end
    return emit()
end

-- ---------------------------------------------------------------- Classic Sabacc
local function sb_card(k,x,y,id,act,fl)
    if id<=60 then
        local suit=(id-1)//15+1
        spr(k,x,y,CARD_W,CARD_H,SUIT_ART[suit],"text",act,fl)
        local v,tone=tostring(card_value(id)),SUIT_TONE[suit]
        txt(k,x+25,y+20,190,"l",3,45,tone,v);txt(k,x,y+344,215,"r",3,45,tone,v)
        return
    end
    local f=(id-61)%8+1
    spr(k,x,y,CARD_W,CARD_H,FACE_ART[f],"text",act,fl)
    local v=tostring(FACE_VALUE[f])
    txt(k,x+25,y+20,190,"l",3,45,"CCD1E0",v);txt(k,x,y+344,215,"r",3,45,"CCD1E0",v)
    txt(k,x,y+262,CARD_W,"c",2,30,"CCD1E0",FACE_NAME[f])
end
local function sb_hidden(k,x,y)
    spr(k,x,y,CARD_W,CARD_H,"card_body","navy","","");spr(k,x,y,CARD_W,CARD_H,"card_back","accent","","")
end
-- One player's row: own cards (clickable in an armed mode), revealed cards, or hidden backs with
-- the protected card face up.
local function sb_row(y,seat)
    local p=seat==1 and "o" or "p"
    local cards=(own(seat) and V.hand) or (V.reveal and V.shown[seat]) or nil
    local count=cards and #cards or V.count[seat]
    local lock=V.lock[seat]
    for i=1,9 do
        local x=PX+(i-1)*STEP
        if i<=count then
            local id=cards and cards[i] or (i==lock and V.field[seat]) or nil
            if id then
                local act,fl="",""
                if own(seat) and mode then
                    if i~=lock and pending==0 then act,fl="card"..i.."_"..V.revision,"h" else fl="d" end
                end
                sb_card(p..i,x,y,id,act,fl)
            else sb_hidden(p..i,x,y) end
            if i==lock then spr(p..i,x-15,y-20,270,480,"field_ring","notice","","") end
        else spr("",x,y,CARD_W,CARD_H,"card_slot","CCD1E038","","") end
    end
end
local function sb_rail(y,seat,label)
    local shown=(own(seat) and V.hand) or (V.reveal and V.shown[seat]) or nil
    local flag=(V.caller==seat and "CALLED") or (not V.present[seat] and "LEFT")
        or ((V.phase=="play" or V.phase=="bet") and V.turn==seat and not label and "TO PLAY") or nil
    local chips=V.chips[seat].." chips"
    local right
    if shown then right=width("TOTAL",2,50)+40+width(signed(hand_total(shown)),3,80)
    else right=width(V.count[seat].." CARDS",2,50) end
    local left=width(chips,2,62)+60+(flag and 60+width(flag,2,50) or 0)
    line(PX,y,CW,140)
    if label then st(2,55,"accent",label)
    else st(2,70,(V.phase=="play" or V.phase=="bet") and V.turn==seat and "notice" or "text",fit(nm(seat),2,70,CW-right-left-120)) end
    sg(60);st(2,62,"field",chips)
    if flag then sg(60);st(2,50,flag=="LEFT" and "muted" or "notice",flag) end
    sfill("accent")
    if shown then
        local k,t=rank(shown)
        st(2,50,"muted","TOTAL");sg(40);st(3,80,k==0 and "bad" or (k>=2 and "notice" or "text"),signed(t))
    else st(2,50,"muted",V.count[seat].." CARDS") end
end
local function sb_pot(x,y,n,tone,label)
    local k=n==0 and 0 or (n+4)//5
    if k>6 then k=6 end
    for i=1,k do spr("",x,y+180-(i-1)*25,160,50,"chip",tone,"","") end
    txt("",x+190,y+20,600,"l",2,50,"muted",label)
    txt("",x+190,y+100,600,"l",3,90,"text",tostring(n))
end
local function sabacc_doc()
    local s,ph=V.seat,V.phase
    local top,bot=1,2
    if s>0 then top,bot=3-s,s end
    local myturn=s>0 and (ph=="play" or ph=="bet") and V.turn==s
    local h=s>0 and 2980 or 2700
    local sub
    if ph=="finished" then sub=result_sentence()
    else
        sub="Hand "..V.handno.." of 5, round "..V.round.." of 6."
        if s==0 then sub=(V.watchers>1 and "Watching with "..(V.watchers-1).." other"..(V.watchers>2 and "s" or "").."." or "Watching.").." "..sub
        else sub=sub.." Aim for +23 or -23." end
    end
    begin(h,"CLASSIC SABACC",sub)
    sb_rail(480,top,nil);sb_row(640,top)
    clock_rail(1130,"TABLE")
    sb_pot(PX,1290,V.pot,"accent","HAND POT")
    sb_pot(1000,1290,V.sabacc_pot,"CCD1E0","SABACC POT")
    if V.dice[1]>0 and V.dice[2]>0 then
        txt("",1700,1330,550,"r",2,50,"muted","LAST ROLL")
        txt("",1700,1410,550,"r",2,60,V.shifted and "notice" or "field",V.shifted and "Doubles. Shift!" or "No shift")
        spr("",2280,1345,160,160,"die_"..V.dice[1],"CCD1E0","","");spr("",2470,1345,160,160,"die_"..V.dice[2],"CCD1E0","","")
    else txt("",1700,1370,930,"r",2,50,"muted","NO ROLL YET") end
    sb_rail(1600,bot,s>0 and "YOUR HAND" or nil);sb_row(1760,bot)
    local text,tone="",(myturn and "notice" or "muted")
    local op=3-V.turn
    if ph=="bet" then
        if myturn then
            if V.bet==2 and V.bettor~=s then
                text=short(op).." bet 2 chips. "..(V.chips[s]>=2 and "Match it or fold." or "You cannot match, so you must fold.")
            else text="Your bet. Check, or bet 2 chips." end
        else text=short(V.turn).." is betting." end
    elseif ph=="play" then
        if myturn then
            if mode=="trade" then text="Choose a card to exchange."
            elseif mode=="lock" then text="Choose a card to protect."
            elseif V.caller>0 and V.caller~=s then text=short(V.caller).." called. This is your last turn."
            elseif V.round>=4 and V.caller==0 then text="Your turn. From round 4 you may call the hand."
            else text="Your turn. Draw, exchange, hold or fold." end
        else text=short(V.turn).." to play." end
    elseif ph=="between" then
        text=result_sentence();tone="notice"
        if s>0 then
            if V.ready[s] then text=text.." Waiting for "..short(3-s).."." elseif V.ready[3-s] then text=text.." "..short(3-s).." is ready." end
        end
    else text=match_sentence();tone="notice" end
    if screen=="confirm" then text,tone="Leaving now forfeits the match. Are you sure?","bad" end
    status(tone,cut(text,96))
    minis()
    if s>0 and screen~="confirm" then
        line(100,2250,2600,240)
        if ph=="bet" and myturn then
            if V.bet==2 and V.bettor~=s then rb(rev("match"),"p",V.chips[s]>=2,"MATCH 2")
            else rb(rev("check"),"p",true,"CHECK");rb(rev("bet"),"p",V.chips[s]>=2,"BET 2") end
        elseif ph=="play" and myturn then
            if mode then
                sb("cancel","m",true,"CANCEL")
                if mode=="lock" then rb(rev("clear"),"p",V.lock[s]>0,"CLEAR FIELD") end
            else
                local free=false
                for i=1,#V.hand do if i~=V.lock[s] then free=true end end
                rb(rev("draw"),"p",#V.hand<9,"DRAW");rb(rev("exch"),"p",free,"EXCHANGE")
                rb(rev("hold"),"p",true,"HOLD");rb(rev("field"),"p",not V.fieldused,"FIELD")
            end
        elseif ph=="between" then rb(rev("next"),"p",not V.ready[s],"NEXT HAND") end
    end
    if screen=="confirm" then confirm_footer()
    else
        local left={}
        if ph=="play" and myturn and not mode and V.round>=4 and V.caller==0 then left[1]={rev("call"),"p",true,"CALL",true} end
        local right={}
        if myturn then right[1]={rev("fold"),"m",true,"FOLD",true} end
        footer(left,leave_buttons(right))
    end
    return emit()
end

-- ---------------------------------------------------------------- events
local function render()
    if not up then return end
    local doc
    -- the builder belongs to a seat at a Pazaak table before the deal; anything else ends it
    if screen=="deck" and not (V and V.kind=="state" and V.phase=="waiting" and V.game=="pazaak" and V.seat>0) then
        screen="main";saving=false
        if #draft>0 then kept=draft end   -- offered again the next time the builder opens
    end
    if offline then doc=offline_doc()
    elseif screen=="rules" then doc=rules_doc()
    elseif screen=="deck" then doc=deck_doc()
    elseif not V or V.kind=="lobby" then doc=lobby_doc()
    elseif V.phase=="waiting" then doc=waiting_doc()
    elseif V.game=="pazaak" then doc=pazaak_doc()
    else doc=sabacc_doc() end
    if not sf.scene(doc) then up=false end
end
-- quiet: a background request (touch) that shows nothing when the host refuses it.
local function request(action,arg,id,revision,quiet)
    if seq>=LIMIT then flash={tone="bad",text="Reconnect to keep playing at the card tables."};return end
    seq=seq+1
    local ok,why=sf.send("PS3|"..seq.."|"..id.."|"..revision.."|"..action.."|"..arg)
    if not ok then
        pending=0
        -- only "offline" means there is no server session; the host's other refusals (its send
        -- rate, a full outbox, the event budget) pass, so the player just tries again
        if why=="offline" then offline=true
        elseif not quiet then flash={tone="bad",text="The card tables are busy. Try again in a moment.",hold=true} end
        return
    end
    offline=false;pending=seq;pending_leave=action=="leave" or action=="unwatch"
end
local function at_table(action,arg) request(action,arg,V.id,V.revision) end
-- The builder tells the server its table is in use: when it opens and every third edit, never
-- over an outstanding request (the server restarts the idle clock at most every 10 seconds).
local function touch(edited)
    if edited then edits=edits+1;if edits<3 then return end end
    if pending>0 or not (V and V.kind=="state") then return end
    edits=0;request("touch","",V.id,V.revision,true)
end
-- Open the builder on `cards`, or on a draft an earlier table took away.
local function builder(cards)
    screen,draft,flash,edits="deck",C.copy(kept or cards),nil,0
    if kept then flash={tone="notice",text="Your unsaved deck is back.",hold=true};kept=nil end
    touch(false)
end
local function say(tone,text,hold,mark)
    flash={tone=tone,text=text,hold=hold,mark=mark}
    if not up then sf.notice(text) end
end
local function mark(v) return v.kind=="lobby" and "lobby" or v.id..":"..v.revision end

return {
    open=function()
        up=true;keepmini=false
        if screen=="confirm" then screen="main" end
        request("sync","",0,0)
        render()
    end,
    close=function() up=false;mode=nil;keepmini=false;if screen=="confirm" then screen="main" end end,
    -- The server session went live: a table opened before it (the offline screen) asks again.
    session=function(value)
        if value~="up" or not up or not offline then return end
        flash=nil;request("sync","",0,0)
        render()
    end,
    action=function(id)
        if type(id)~="string" or not EN[id] then return end
        local p=C.split(id,"_")
        local verb,index=p[1],nil
        local head=string.sub(verb,1,4)
        if (head=="side" or head=="card") and #verb==5 then verb,index=head,string.sub(p[1],5) end
        keepmini=false
        if verb=="rules" then screen="rules"
        elseif verb=="back" or verb=="keep" then screen="main"
        elseif verb=="more" then
            local n=V and V.kind=="lobby" and #V.tables or 0
            page=page>=(n+ROWS-1)//ROWS and 1 or page+1
        elseif verb=="cancel" then mode=nil
        elseif verb=="forfeit" then screen="confirm";mode=nil;flash=nil
        elseif verb=="retry" then flash=nil;request("sync","",0,0)
        -- the deck builder: edited here, sent only by SAVE DECK (EN already refused a dimmed card)
        elseif verb=="edit" then builder(V.custom or {})
        elseif verb=="add" then
            local c=C.of_rank(C.uint(p[2] or "",18) or 1);local k,i=C.rank(c),#draft+1
            while i>1 and C.rank(draft[i-1])>k do draft[i]=draft[i-1];i=i-1 end
            draft[i]=c;touch(true)
        elseif verb=="del" then C.remove(draft,C.uint(p[2] or "",10) or 1);touch(true)
        elseif verb=="empty" then draft={};touch(true)
        elseif verb=="save" then
            flash=nil
            if V and V.kind=="state" then at_table("deck",C.join(draft,","));saving=pending>0 end
        elseif verb=="create" then flash=nil;request("create",p[2],0,0)
        elseif verb=="join" or verb=="watch" then flash=nil;request(verb,"",C.uint(p[2],LIMIT),0)
        elseif verb=="leave" or verb=="unwatch" then
            screen="main";flash=nil
            if V and V.kind=="state" then at_table(verb,"") end
        else
            -- Revision-bound: the last part is the revision the button was drawn for.
            local r=C.uint(p[#p],LIMIT)
            if not V or V.kind~="state" or r~=V.revision then render();return end
            flash=nil
            if verb=="exch" then mode="trade"
            elseif verb=="field" then mode="lock"
            elseif verb=="side" then
                -- a flip card is armed first: its sign is chosen with PLAY +N / PLAY -N
                local i=C.uint(index,4)
                if i and V.hand and type(V.hand[i])=="string" then mode=i else at_table("side",index) end
            elseif verb=="flip" then
                local i=C.uint(p[2] or "",4)
                if i and V.hand and type(V.hand[i])=="string" then at_table("side",i..(p[3]=="m" and "-" or "+")) end
                mode=nil
            elseif verb=="card" then
                if mode then at_table(mode,index) end
                mode=nil
            elseif verb=="clear" then at_table("lock","0");mode=nil
            elseif verb=="pre" then
                -- CUSTOM with no deck yet opens the builder; choosing it with one sends the choice
                if p[2]=="custom" and not V.custom then builder({}) else at_table("preset",p[2]) end
            elseif verb=="clock" then if p[2]=="on" or p[2]=="off" then at_table("clock",p[2]) end
            elseif GAME[verb] then at_table(GAME[verb],"") end
        end
        render()
    end,
    message=function(payload)
        local f=C.fields(payload)
        if not f or f.protocol~="3" or not C.uint(f.ack or "",LIMIT) then return end
        local ack=C.uint(f.ack,LIMIT)
        if f.kind=="error" then
            local code=word(f.code,24);if not code then return end
            pending,pending_leave,saving=0,false,false   -- a refused deck keeps the builder open
            say(code=="server_full" and "notice" or "bad",ERRORS[code] or "The server refused that request.",true)
            render();return
        end
        local nv
        if f.kind=="lobby" then nv=parse_lobby(f) elseif f.kind=="state" then nv=parse_state(f) end
        if not nv then return end
        if nv.kind=="state" and V and V.kind=="state" and V.id==nv.id and nv.revision<V.revision then return end
        local answer=pending>0 and ack>=pending
        local note=word(f.notice,24)
        -- A pushed lobby (PROTOCOL.md "Lobby push": ack below the outstanding seq, or nothing
        -- outstanding) never replaces a table by itself: leaving a table is either the answer to
        -- our own leave/unwatch or arrives with a notice. Outside that it only refreshes the list,
        -- which the lobby screen shows (and the rules / offline screens keep for BACK).
        if nv.kind=="lobby" and V and V.kind=="state" and not answer and not note then return end
        if answer then pending=0;offline=false end
        -- A lobby pushed while we were at a table keeps the minimised pill instead of popping it open.
        if nv.kind=="lobby" and V and V.kind=="state" and not (answer and pending_leave) then keepmini=true end
        if answer then
            pending_leave=false
            if saving then saving=false;screen="main" end   -- the deck was taken: back to the table
        end
        local changed=not V or V.kind~=nv.kind or (nv.kind=="state" and (V.id~=nv.id or V.revision~=nv.revision))
        if changed then mode=nil end
        if screen=="confirm" and (nv.kind~="state" or nv.phase=="finished" or nv.phase=="waiting") then screen="main" end
        local m=mark(nv)
        if flash then
            if flash.hold then flash.hold=false;flash.mark=m elseif flash.mark~=m then flash=nil end
        end
        V=nv
        if note then say("notice",NOTICES[note] or "The table changed.",false,m) end
        render()
    end
}
