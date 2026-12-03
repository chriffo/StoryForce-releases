-- Text Alerts client (client only, no server half). The player keeps a list of words and names;
-- when one appears in a chat line they can see, a sound plays (sf.game_sound), the word flies
-- from the screen centre onto the line (sf.callout), it stays highlighted there (sf.chat_mark)
-- and, while the game is in the background, the taskbar button flashes (sf.attention). Each of
-- these can be switched off, and so can each chat channel and each person (FILTERS tab).
--
--   W (words.lua)  the word rules and the matcher        S (store.lua)  the settings
--
-- Rules this file keeps, and why:
--   1. A scene document must be valid or the plugin FAILS: every text goes through sf.clean
--      (tx / st / t0 below), every number is computed here, every rectangle stays inside the
--      panel, a list's selected / show name one of its own rows.
--   2. A malformed argument to a host call RAISES (fails the plugin): every word, colour, path
--      and offset is checked before it reaches one. A refusal (false, reason) is never fatal.
--   3. ONE settings write per event (sf.data allows 8, and the store limits the write rate):
--      changes only set `dirty`, and flush() writes once at the end of the event that made them.
--   4. Every optional host call may answer "unavailable" (an older game): the plugin then does
--      less, never fails. That includes sf.now() (the sound's cooldown: without a clock there is
--      no cooldown, the host's own sound rate still applies), sf.find_words declining a line
--      ("rate": that line simply does not alert), sf.chat_line (no PEOPLE, no mutes, no skipping
--      by language; FILTERS says why), sf.attention ("unavailable" is named under LAST ALERT)
--      and the focus event never coming (then every alert asks sf.attention and the host
--      answers "denied" while the game is in front).
--   5. The `chat` event runs under a 20 ms cap and a 32-call budget: it never builds a scene or
--      the matcher, never asks sf.self() (the character arrives as the self_character event,
--      which the host also raises once at the first snapshot), never asks sf.focus() (nothing does:
--      the focus event keeps `focus_state`) and never writes settings. Its calls: sf.chat_line 1,
--      sf.find_words 1, sf.chat_mark up to W.MARKS (16), sf.callout 1, sf.now 1, sf.game_sound 1,
--      sf.attention 1, sf.timer 1 = 23 at most.
--   6. Every list click names the list revision (`rev`) of the document it was made on. A list's
--      rev changes whenever the rows it shows stand for different things (an entry added,
--      removed or moved, another view), so a click made on an older list is DROPPED, never
--      applied to whatever row n holds now. Rows are resolved through the snapshot kept when the
--      document was built (SHOWN), never by recounting.
-- Layout rules learnt from the host (sf_pluginscene.c): a `seg` that would leave the panel is
-- silently NOT drawn, so every button gets a line with room for it (long text goes in a txt or
-- is shortened first); a row's right note is cut with "..." past 45% of the row, so the notes
-- here stay short; the host draws the status line from PH - 460, so content stays above BOTTOM;
-- a sprite draws OVER the host's title, so the backing box starts below the subtitle.
-- Coordinates are TENTHS of a virtual 640x480 unit, panel-local.

local PW,PH,PX,CW=3600,4000,170,3260
local BOTTOM=PH-460                           -- the status line's top: nothing above it reaches lower
local RH=190                                  -- list row height
local STRIP=655                               -- the selected-word strip under a word list
local COOL=1.5                                -- seconds: one alert sound per this long at most
local PEOPLE_MAX=64                           -- speakers remembered this session
local WELL,BACKING="0A0D1480","0B0F1A70"      -- the dark well behind a list, the backing behind it all
-- the highlight colours offered: code, swatch tone (the game's colour for that code), name
local SWATCH={{"1","FF0000","red"},{"2","00FF00","green"},{"3","FFFF00","yellow"},{"4","0000FF","blue"},
    {"5","00FFFF","cyan"},{"6","FF00FF","magenta"},{"7","FFFFFF","white"},{"8","FF8000","orange"},
    {"a","F50057","pink"},{"d","FAA826","gold"},{"e","FFD600","bright yellow"},{"i","2978FF","bright blue"},
    {"p","AB00FF","purple"},{"q","FF1745","bright red"},{"t","00E675","bright green"},{"w","FF6E00","bright orange"}}
local CHAN_LABEL={say="SAY",me="EMOTE",tell="PRIVATE",team="TEAM",ooc="OOC",com="COMLINK",whisper="WHISPER",
    shout="SHOUT",npc="NPC",dn="DIRECTOR NOTES",roll="ROLLS",other="OTHER"}
local CHAN_X={0,1480,2420}                    -- FILTERS: the three channel columns, from PX
local CHAN_W={1400,900,CW-2420}
local WHY={rate="too fast",denied="not allowed now",none="nothing there",full="limit reached",
    unavailable="not available on this game version",refused="refused"}
local function why_text(why) return WHY[why] or WHY.refused end

-- ---------------------------------------------------------------- state
local ST,store,skipped                        -- settings; "ok" | "foreign" | "newer" | "unreadable"; parts left out
local touched=false                           -- changed since loading (an unreadable file is then not re-read)
local dirty=false
local me={known=false,slug="",name=""}        -- the character being played ("" = none)
local IX                                      -- the matcher for the lists that apply now
local sound_at                                -- sf.now() of the last alert sound, nil = none or no clock
local busy=0                                  -- lines sf.find_words declined ("rate")
local held={muted=0,lang=0}                   -- alerts held back: a muted speaker, a line not understood
local last                                    -- the last alert (on_chat says what each part did)
local focus_state                             -- the last `focus` event: "focused" | "unfocused" | "minimised" | nil (none yet)
local cl_off=false                            -- sf.chat_line's last answer was "unavailable" (FILTERS says so)

-- PEOPLE (session only: a speaker key means nothing after a map change or a restart)
local PPL={}                                  -- key -> {key=, name=, kind=, lines=, heard=}
local ORDER={}                                -- the same entries, oldest first seen first
local MUTED={}                                -- key -> true
local heard_n=0                               -- counts lines, orders `heard`

local up=false
local tab="words"                             -- "words" | "alerts" | "filters"
local view="main"                             -- words tab: "main" | "char" (another character's list)
local view_slug,view_name                     -- view "char": whose list, and the name its row showed
local forget                                  -- view "char": the slug waiting for REALLY FORGET
local editing                                 -- {list=, entry=, word=} while the edit dialog is open
local adding                                  -- {key=, slug=} while the add dialog is open (slug nil: everyone)
local status                                  -- {tone=, text=}
local EN={}                                   -- the action ids the document on screen offers
local QUICK={}                                -- the empty WORDS screen's quick-add words: q1..q3

-- lists on screen (rule 6)
local UID,REV=0,0
local SHOWN={}                                -- list key -> {rev=, sig=, items={...}} as last built
local SEL={}                                  -- word list key -> the selected entry
local SHOW={}                                 -- list key -> an entry to scroll into view once

local function set_status(tone,text) status={tone=tone,text=text} end

local function load()
    local v,why=sf.data.get("profile","settings")
    if v==nil then
        ST,skipped=S.defaults(),0
        if why=="none" then store="ok"
        elseif why=="corrupt" then store="foreign"   -- no longer decodes: starting afresh, saved over
        else store="unreadable" end               -- unavailable: never saved over
        return
    end
    if type(v)=="string" then ST,store,skipped=S.decode(v)   -- 0.4.0's text, moved here by the host once
    else ST,store,skipped=S.load(v) end
end

-- The lists that apply now: the global one, and the character's own while one is played.
local function char_list()
    if me.slug=="" then return nil end
    local c=S.find_char(ST,me.slug)
    return c
end
-- The name a character's list goes under: the one kept with it, else the name of the character
-- being played, else the name its OTHER CHARACTERS row showed when it was opened (that list may
-- since have been emptied and dropped), else the key itself.
local function owner_name(slug)
    local c=S.find_char(ST,slug)
    if c then return c.name end
    if slug==me.slug and me.name~="" then return me.name end
    if slug==view_slug and view_name then return view_name end
    return slug
end
-- A name short enough for a line: the whole name when it is at most max bytes, else its first
-- word, cut to max. Names are scene text already (S.name), so the result is too.
local function first_name(name) return sf.split(name," ",2)[1] end
local function short_name(name,max)
    if #name<=max then return name end
    local f=first_name(name)
    if #f>max then f=string.sub(f,1,max) end
    return f
end
local function rebuild()
    local lists={ST.global}
    local c=char_list()
    if c then lists[2]=c.words end
    IX=W.index(lists)
end
local function set_me(slug,name)
    me.known=true
    me.slug=S.slug(slug) and slug or ""       -- "" and "*extra" get no list of their own
    me.name=S.name(name) or me.slug
end
local function refresh_self()
    local t,why=sf.self()
    if t then set_me(t.character,t.name);return true end
    if why=="unavailable" then set_me("","");return true end   -- an older game: the global list only
    return false                              -- nothing yet (before the first snapshot): ask again later
end

local function flush()
    if not dirty then return end
    dirty=false
    if store=="newer" then set_status("bad","Saved by a newer version: not saved.");return end
    if store=="unreadable" then set_status("bad","Settings could not be read: not saved.");return end
    -- never over 16384 bytes, so never raises (store.lua, FORMAT 3)
    local ok,why=sf.data.put("profile","settings",S.save(ST))
    if ok then store="ok"
    elseif why=="unavailable" then set_status("bad","Not saved: the settings could not be written.")
    else set_status("bad","Not saved: "..why_text(why)..".") end
end
local function changed(rebuild_too)
    dirty,touched=true,true
    if rebuild_too then rebuild() end
end

load()
refresh_self()
rebuild()

-- ---------------------------------------------------------------- the chat event
-- The ALERTS and FILTERS tabs show what chat did, but a chat event never draws (rule 5): it asks
-- for a redraw a moment later instead. One at a time, because arming the same id again would
-- push the pending one back for as long as a burst of lines lasts. Without a timer (an older
-- game) the tab still updates on the next click.
local redraw_due=false
local function redraw_soon()
    if not up or (tab~="alerts" and tab~="filters") or redraw_due then return end
    redraw_due=sf.timer("redraw",250) and true or false
end
-- callout text: 1..40 bytes, none below 32, no 127, no ^ or | (bytes >= 0x80 pass)
local function callout_text(s)
    if #s<1 or #s>40 then return false end
    for i=1,#s do
        local b=string.byte(s,i)
        if b<32 or b==127 or b==94 or b==124 then return false end
    end
    return true
end
-- A line's speaker (sf.chat_line's answer c, c.key set): counted on the FILTERS tab. At most
-- PEOPLE_MAX are kept; past that the one heard longest ago goes, an unmuted one first (a muted
-- one that speaks again comes back still muted: MUTED is kept apart).
local function hear(c)
    heard_n=heard_n+1
    local p=PPL[c.key]
    if p then
        p.lines,p.heard,p.name,p.kind=p.lines+1,heard_n,c.speaker,c.kind
        return p
    end
    if #ORDER>=PEOPLE_MAX then
        local at
        for i,q in ipairs(ORDER) do
            if not at or (MUTED[ORDER[at].key] and not MUTED[q.key])
               or ((not MUTED[q.key])==(not MUTED[ORDER[at].key]) and q.heard<ORDER[at].heard) then at=i end
        end
        PPL[ORDER[at].key]=nil
        table.remove(ORDER,at)
    end
    p={key=c.key,name=c.speaker,kind=c.kind,lines=1,heard=heard_n}
    PPL[c.key]=p
    ORDER[#ORDER+1]=p
    return p
end
-- detail "<id> <channel> <own> <body>", already checked by the runtime
local function on_chat(text,detail)
    local d=sf.split(detail," ",5)
    if d[3]=="1" then return end
    local id,body=tonumber(d[1]),tonumber(d[4])
    if not id or not body then return end
    -- who spoke and whether the shown words are the real ones: one host call a line
    local who,understood
    local c,why=sf.chat_line(id)
    if c then
        cl_off=false
        understood=c.understood
        if c.key then who=hear(c);if tab=="filters" then redraw_soon() end end
    elseif why=="unavailable" then cl_off=true end
    if not ST.chan[d[2]] then return end
    if not (ST.sound or ST.callout or ST.mark or ST.flash) then return end
    if IX.count==0 then return end
    local found=W.find(IX,text,body>0 and body or 1,W.MARKS)
    if not found then busy=busy+1;redraw_soon();return end   -- declined: no alert for this line, never a failure
    if #found==0 then return end
    if who and MUTED[who.key] then held.muted=held.muted+1;redraw_soon();return end
    if ST.skip and understood==false then held.lang=held.lang+1;redraw_soon();return end
    local f=found[1]
    -- what each part did, for LAST ALERT: nil = that part is switched off
    last={word=f.word,chan=CHAN_LABEL[d[2]] or d[2],from=who and who.name,marks=0}
    if ST.mark then
        -- every listed word in the line gets its own mark (W.find gives them all, never overlapping)
        last.mark="on"
        for _,m in ipairs(found) do
            local ok,why=sf.chat_mark(id,m.s,m.e,ST.colour)
            if ok then last.marks=last.marks+1
            else
                last.mark=why or "refused"
                if why~="refused" then break end      -- "full", "none", "unavailable": no more will go
            end
        end
    end
    if ST.callout then
        -- the word exactly as it was written in the line (its case); the listed spelling only if
        -- that would break the callout text rule (never for an ASCII word: kept for safety)
        local word=string.sub(text,f.s,f.e)
        if not callout_text(word) then word=f.word end
        local ok,why=sf.callout(word,ST.colour,"chat",id,f.s)
        last.callout=ok and "shown" or (why or "refused")
    end
    if ST.sound then
        local now=sf.now()
        if now and sound_at and now>=sound_at and now-sound_at<COOL then last.sound="cool"
        elseif ST.volume==0 then last.sound="vol0"
        else
            local ok,why=sf.game_sound(ST.path,ST.volume)
            last.sound=ok and "played" or (why or "refused")
            if ok then sound_at=now end
        end
    end
    if ST.flash then
        -- the settled state from the focus event; unknown (no event yet, or an older game): ask,
        -- and the host answers "denied" while the game is in front
        if focus_state=="focused" then last.flash="front"
        else
            local ok,why=sf.attention("brief")
            if ok then last.flash="flashed"
            elseif why=="denied" then last.flash="front"
            else last.flash=why or "refused" end
        end
    end
    redraw_soon()
end

-- LAST ALERT's second line: what worked, or in plain words what did not
local function cap(s) return string.upper(string.sub(s,1,1))..string.sub(s,2) end
local function join_and(t)
    if #t==1 then return t[1] end
    local head={}
    for i=1,#t-1 do head[i]=t[i] end
    return table.concat(head,", ").." and "..t[#t]
end
local ONE_OK={sound="Sound played.",["big word"]="Big word shown.",highlight="Highlight shown.",["taskbar flash"]="Taskbar flashed."}
-- a reason in a few words, for a summary naming several parts with different reasons
local SHORT={cool="just played",vol0="volume 0",flashrate="just flashed",rate="too fast",denied="not allowed",
    none="line gone",full="line full",unavailable="old game version",refused="refused"}
local function last_summary(l)
    local ok,bad={},{}   -- bad: {name, reason, short reason key, sentence when it is the only one}
    if l.sound=="played" then ok[#ok+1]="sound"
    elseif l.sound=="cool" then bad[#bad+1]={"sound","it played a moment ago","cool","The sound was skipped: it played a moment ago."}
    elseif l.sound=="vol0" then bad[#bad+1]={"sound","the volume is 0","vol0","The sound was silent: the volume is 0."}
    elseif l.sound=="none" then bad[#bad+1]={"sound","file not found","none","The sound did not play: its file was not found."}
    elseif l.sound then bad[#bad+1]={"sound",why_text(l.sound),l.sound,"The sound did not play: "..why_text(l.sound).."."} end
    if l.callout=="shown" then ok[#ok+1]="big word"
    elseif l.callout then bad[#bad+1]={"big word",why_text(l.callout),l.callout,"The big word did not show: "..why_text(l.callout).."."} end
    if l.mark then
        if l.marks>0 then ok[#ok+1]="highlight"
        else bad[#bad+1]={"highlight",why_text(l.mark),l.mark,"The highlight did not show: "..why_text(l.mark).."."} end
    end
    if l.flash=="flashed" then ok[#ok+1]="taskbar flash"
    elseif l.flash=="rate" then bad[#bad+1]={"taskbar flash","it flashed a moment ago","flashrate","The taskbar did not flash again: it flashed a moment ago."}
    elseif l.flash and l.flash~="front" then bad[#bad+1]={"taskbar flash",why_text(l.flash),l.flash,"The taskbar did not flash: "..why_text(l.flash).."."} end
    if #bad==1 then return bad[1][4] end
    if #bad>1 then
        -- grouped by reason, in the order they came: one reason in full ("sound and highlight
        -- (not available on this game version)"), several in a few words each
        local groups,at={},{}
        for _,b in ipairs(bad) do
            local g=at[b[2]]
            if not g then g={names={},why=b[2],short=SHORT[b[3]] or b[2]};at[b[2]]=g;groups[#groups+1]=g end
            g.names[#g.names+1]=b[1]
        end
        local parts={}
        for i,g in ipairs(groups) do parts[i]=join_and(g.names).." ("..(#groups==1 and g.why or g.short)..")" end
        return "Not shown: "..table.concat(parts,", ").."."
    end
    if #ok==0 then return "The game was in front: no taskbar flash needed." end
    if #ok==1 then return ONE_OK[ok[1]] end
    return cap(join_and(ok))..(#ok==2 and " both shown." or " all shown.")
end

-- ---------------------------------------------------------------- document building
local D,Y={},0
local function add(s) D[#D+1]=s end
local function clean(s,max)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,max)
    if t=="" then return nil end
    return t
end
-- a row field: "" or TEXT (a list row may leave text, right and labels empty)
local function t0(s,max) if type(s)~="string" then return "" end return sf.clean(s,max) end
-- a text element: x, y, w, align, font, scale, tone, text (nothing when the text cleans to "")
local function tx(x,y,w,align,font,sc,tone,s)
    local t=clean(s,96)
    if t then add("txt||"..x.."|"..y.."|"..w.."|"..align.."|"..font.."|"..sc.."|"..tone.."|"..t) end
end
local function box(x,y,w,h,tone) add("spr||"..x.."|"..y.."|"..w.."|"..h.."|white|"..tone.."||") end
-- a small orange section label
local function label(s) tx(PX,Y,CW,"l",1,52,"accent",s);Y=Y+150 end
-- a flow line at Y (the caller moves Y on); its segs follow
local function line(h,x,w) add("line|"..(x or PX).."|"..Y.."|"..(w or CW).."|"..h) end
local function st(tone,s,sc,font) local t=clean(s,96);if t then add("seg|t|"..(font or 2).."|"..(sc or 55).."|"..tone.."|"..t) end end
local function sg(w) add("seg|g|"..w) end
local function sfill(tone) add("seg|f|"..(tone or "00000000")) end
-- a muted hairline across the content width
local function rule() line(60);sfill("muted");Y=Y+110 end
-- a button; primary = accent. Never disabled here: a refusal explains itself in the status line.
local function sb(act,label_,primary)
    EN[act]=true
    add("seg|b|"..act.."|"..(primary and "p" or "m").."|1|"..(clean(label_,24) or "OK"))
end
-- a toggle (ui.widgets): the switch, then its label ("" = none; at most 24 bytes, so a longer
-- one goes in a text seg after it)
local function so(act,on,label_)
    EN[act]=true
    add("seg|o|"..act.."|"..(on and "1" or "0").."|1|"..t0(label_,24))
end
-- a button's width, generously estimated (font 2 at 0.75, capitals, plus the host's padding)
local function btn_w(s) return #s*90+120 end

local function uid(t) if not t.u then UID=UID+1;t.u=UID end return t.u end
-- A list (ui.widgets) of `items` at Y, `vis` rows high, on a dark well. rowf(item) -> tone,
-- text, right, then up to two (action, label) pairs. The rev stays while the rows stand for the
-- same entries in the same order (an edited word, a changed count or button keep it) and moves
-- on otherwise (rule 6). sel / show: an entry to draw selected / to scroll into view (nil = none).
local function list(key,items,rowf,sel,show,vis)
    local ids,snap,seln,shown={},{},0,0
    for i,it in ipairs(items) do
        ids[i]=uid(it);snap[i]=it
        if it==sel then seln=i end
        if it==show then shown=i end
    end
    local sig=table.concat(ids,",")
    local old=SHOWN[key]
    local rev
    if old and old.sig==sig then rev=old.rev else REV=REV+1;rev=REV end
    SHOWN[key]={rev=rev,sig=sig,items=snap}
    EN[key]=true
    local h=math.max(1,vis)*RH
    box(PX-40,Y-30,CW+80,h+60,WELL)
    add("list|"..key.."|"..PX.."|"..Y.."|"..CW.."|"..h.."|"..RH.."|"..seln.."|"..shown.."|"..rev)
    for _,it in ipairs(items) do
        local tone,text,right,a1,l1,a2,l2=rowf(it)
        if a1 then EN[a1]=true end
        if a2 then EN[a2]=true end
        add("row|"..tone.."|"..t0(text,96).."|"..t0(right,48).."|"..(a1 or "").."|"..(a1 and t0(l1,24) or "")..
            "|"..(a2 or "").."|"..(a2 and t0(l2,24) or ""))
    end
    Y=Y+h+70
end
-- how many rows fit in `room` tenths, between 1 and n
local function fit(room,n) return math.max(1,math.min(n,room//RH)) end

local function index_of(t,e)
    if not t then return nil end
    for i,x in ipairs(t) do if x==e then return i end end
    return nil
end
-- the word list an entry of list `key` lives in now (nil: gone)
local function home(key,e)
    if not e then return nil end
    if key=="l_words" then
        if index_of(ST.global,e) then return ST.global,W.GLOBAL end
        local c=char_list()
        if c and index_of(c.words,e) then return c.words,W.CHAR end
    elseif key=="l_char" and view_slug then
        local c=S.find_char(ST,view_slug)
        if c and index_of(c.words,e) then return c.words,W.CHAR end
    end
    return nil
end
local function cur_key() return view=="char" and "l_char" or "l_words" end
local function sel_of(key)
    local e=SEL[key]
    if e and home(key,e) then return e end
    SEL[key]=nil
    return nil
end
-- the main view's list: the everyone words, then the played character's own
local function combined()
    local items={}
    for _,e in ipairs(ST.global) do items[#items+1]=e end
    local c=char_list()
    if c then for _,e in ipairs(c.words) do items[#items+1]=e end end
    return items,c
end
-- every character list except the one being played
local function other_chars()
    local t={}
    for _,c in ipairs(ST.chars) do if c.slug~=me.slug then t[#t+1]=c end end
    return t
end
local function words_n(n) return n..(n==1 and " word" or " words") end
-- the right note of a row of the played character's own words, at most 25 bytes so the row
-- shows it whole: the full name, else the first name, else that cut
local function only_note(inside)
    local suf=inside and " only, inside words" or " only"
    if #me.name+#suf<=25 then return me.name..suf end
    local f=first_name(me.name)
    if #f+#suf>25 then f=string.sub(f,1,25-#suf) end
    return f..suf
end

-- the strip under a word list: the selected word with EDIT / REMOVE and its switches, or a hint.
-- STRIP tall. only: show the "only as" switch (the main view with a character), on = in the
-- character's list.
local function word_strip(e,only,only_on)
    box(PX-40,Y-30,CW+80,STRIP-55,WELL)
    if not e then
        tx(PX,Y+220,CW,"c",2,44,"muted","Click a word to change or remove it.")
        Y=Y+STRIP
        return
    end
    line(220);st("text",e.word,70);sfill();sb("edit","EDIT");sg(120);sb("del","REMOVE");Y=Y+250
    line(200);so("ins",e.inside);sg(60);st("text","Inside longer words",48)
    if only then sg(260);so("only",only_on);sg(60);st("text","Only as "..short_name(me.name,16),48) end
    sfill();Y=Y+215
    tx(PX,Y,CW,"l",2,40,"muted",e.inside and ("Matches "..e.word.." inside longer words too.")
        or ("Matches "..e.word.." only as a whole word."))
    Y=Y+STRIP-465
end
-- OTHER CHARACTERS: a label, their list and a footnote; `room` tenths at most (one row at least)
local function others_section(others,room)
    label("OTHER CHARACTERS")
    list("l_chars",others,function(c) return "text",c.name,words_n(#c.words),"open","OPEN" end,nil,nil,
        fit(room-150-70-100,math.min(#others,2)))
    tx(PX,Y-20,CW,"l",2,40,"muted","Their words alert you only while you play them.")
end

local P={}
-- the empty WORDS screen: what this is for, a quick add from the character's name, ADD
function P.words_empty(others)
    local compact=#others>0
    QUICK={}
    if me.slug~="" then
        local _,c=combined()
        for _,p in ipairs(sf.split(me.name," ")) do
            local dup=false
            for _,q in ipairs(QUICK) do if W.same(p,q) then dup=true end end
            if c then for _,e in ipairs(c.words) do if W.same(p,e.word) then dup=true end end end
            for _,e in ipairs(ST.global) do if W.same(p,e.word) then dup=true end end
            if #QUICK<3 and #p<=22 and W.valid(p) and not dup then QUICK[#QUICK+1]=p end
        end
    end
    Y=Y+(compact and 60 or 120)
    tx(0,Y,PW,"c",3,70,"text","No words yet");Y=Y+(compact and 260 or 300)
    tx(0,Y,PW,"c",2,48,"text","Add your name, nicknames and anything you answer to.");Y=Y+150
    tx(0,Y,PW,"c",2,48,"text","When someone says one, you hear it and see it on screen.");Y=Y+(compact and 230 or 330)
    if #QUICK>0 then
        tx(0,Y,PW,"c",1,52,"accent","QUICK ADD FROM YOUR NAME");Y=Y+160
        -- as many buttons on a line as surely fit; a long name gets a line per part
        local i=1
        while i<=#QUICK do
            line(220);sfill()
            local used=0
            while i<=#QUICK do
                local lab="+ "..string.upper(QUICK[i])
                local w=btn_w(lab)+(used>0 and 160 or 0)
                if used>0 and used+w>CW then break end
                if used>0 then sg(160) end
                sb("q"..i,lab,true);used=used+w;i=i+1
            end
            sfill();Y=Y+(compact and 250 or 300)
        end
        Y=Y+(compact and 30 or 100)
    end
    line(220);sfill();sb("add","+ ADD A WORD",true);sfill();Y=Y+(compact and 280 or 380)
    tx(0,Y,PW,"c",2,42,"muted","Choose which chat channels are checked under FILTERS.")
    Y=Y+(compact and 170 or 200)
    if compact then others_section(others,BOTTOM-Y) end
end
function P.words_main()
    local items,c=combined()
    local others=other_chars()
    if #items==0 then return P.words_empty(others) end
    local mine={}
    if c then for _,e in ipairs(c.words) do mine[e]=true end end
    local who=me.slug~="" and (" as "..short_name(me.name,16)) or ""
    line(200);st("muted",words_n(#items)..(#items==1 and " alerts" or " alert").." you"..who..".",46);sfill()
    sb("add","+ ADD A WORD",true);Y=Y+260
    local tail=STRIP+(#others>0 and (150+math.min(#others,2)*RH+170) or 0)
    local sel=sel_of("l_words")
    list("l_words",items,function(e)
        if mine[e] then return "text",e.word,only_note(e.inside) end
        return "text",e.word,e.inside and "everyone, inside words" or "everyone"
    end,sel,SHOW.l_words,fit(BOTTOM-Y-70-tail,#items))
    SHOW.l_words=nil
    word_strip(sel,me.slug~="",sel and mine[sel])
    if #others>0 then others_section(others,BOTTOM-Y) end
end
-- another character's list (OPEN from OTHER CHARACTERS)
function P.words_char()
    local c=S.find_char(ST,view_slug)
    local name=owner_name(view_slug)
    local short=short_name(name,16)
    local items=c and c.words or {}
    line(220);sb("back","< BACK");sg(120);st("text",short.."'s words",58);sfill();sb("add","+ ADD A WORD",true);Y=Y+250
    tx(PX,Y,CW,"l",2,44,"muted","Checked only while you play "..short..". "..#items.." of "..W.CHAR..".");Y=Y+200
    local sel=sel_of("l_char")
    list("l_char",items,function(e) return "text",e.word,e.inside and "inside words" or "whole word" end,
        sel,SHOW.l_char,fit(BOTTOM-Y-70-STRIP-(c and 470 or 0),#items))
    SHOW.l_char=nil
    word_strip(sel,false)
    if not c then return end
    rule()
    tx(PX,Y+40,1400,"l",2,42,"muted","Remove this whole list,")
    tx(PX,Y+170,1400,"l",2,42,"muted","for example after deleting the character.")
    line(220,PX+1450,CW-1450);sfill()
    if forget==view_slug then sb("forget_yes","REALLY FORGET",true);sg(120);sb("forget_keep","KEEP")
    else sb("forget","FORGET "..string.upper(short_name(name,12))) end
    Y=Y+300
end
function P.words()
    if view=="char" and view_slug then P.words_char() else P.words_main() end
end
local function sound_name(p)
    local parts=sf.split(p,"/")
    local b=parts[#parts]
    if #b>24 then b=string.sub(b,1,17).."..."..string.sub(b,-4) end
    return b
end
function P.alerts()
    label("WHEN A WORD COMES UP")
    line(220);so("t_sound",ST.sound);sg(70);st("text","Play a sound",58);sfill();st("muted",sound_name(ST.path),44)
    sg(140);sb("pick","CHANGE",true);sg(110);sb("test","TEST");Y=Y+230
    -- DEFAULT only when it would change something; the slider gives it the room
    local def=ST.path~=S.DEFAULT_SOUND
    line(200);sg(330);st("muted","Volume",46);sg(100)
    add("seg|r|vol|"..ST.volume.."|0|100|5|1|"..(def and 1400 or 1900));EN.vol=true
    sg(110);st("text",tostring(ST.volume),52);sfill()
    if def then sb("default","DEFAULT") end
    Y=Y+250
    for _,t in ipairs({{"t_callout","Show the word big on screen",ST.callout},{"t_mark","Highlight it in the chat line",ST.mark},
                       {"t_flash","Flash the taskbar when you're tabbed out",ST.flash}}) do
        line(220);so(t[1],t[3]);sg(70);st("text",t[2],58);sfill();Y=Y+225
    end
    Y=Y+30;label("COLOUR")
    local tone,name="text","colour code "..ST.colour
    for i,s in ipairs(SWATCH) do
        local x=PX+(i-1)*204
        if s[1]==ST.colour then box(x-26,Y-26,212,172,"accent");tone,name=s[2],s[3] end
        add("spr||"..x.."|"..Y.."|160|120|white|"..s[2].."|col_"..s[1].."|h");EN["col_"..s[1]]=true
    end
    Y=Y+220
    local items=combined()
    local sample=clean(items[1] and items[1].word,16) or "Your name"   -- 16: the colour name keeps its place
    box(PX-40,Y-20,CW+80,310,WELL)
    tx(PX,Y+80,500,"l",2,44,"muted","Preview")
    tx(PX+560,Y+20,CW-560,"l",2,95,tone,sample)
    local nx=math.min(math.max(PX+1240,PX+560+#sample*100+150),PX+CW-700)
    tx(nx,Y+80,PX+CW-nx,"l",2,44,"muted",name)
    Y=Y+370;rule()
    Y=Y-10;label("LAST ALERT");Y=Y-10
    if last then
        local from=clean(last.from,40)
        tx(PX,Y,CW,"l",2,52,"text",last.word..", in "..last.chan..(from and (", from "..from) or "")..".");Y=Y+150
        tx(PX,Y,CW,"l",2,42,"muted",last_summary(last));Y=Y+130
    else
        tx(PX,Y,CW,"l",2,52,"text","No alert yet since the map started.");Y=Y+280
    end
    local more={}
    if held.muted+held.lang>0 then
        local h={}
        if held.muted>0 then h[#h+1]=held.muted.." from muted people" end
        if held.lang>0 then h[#h+1]=held.lang.." not understood" end
        more[#more+1]="Held back: "..table.concat(h,", ").."."
    end
    if busy>0 then more[#more+1]=busy..(busy==1 and " line" or " lines").." too busy to search." end
    if #more>0 then tx(PX,Y,CW,"l",2,42,"muted",table.concat(more," ")) end
end
function P.filters()
    line(160);st("accent","CHECK LINES FROM",52,1);sfill();sb("ch_all","ALL ON");sg(120);sb("ch_none","ALL OFF");Y=Y+230
    local C=S.CHANNELS
    for r=0,3 do
        for k=1,3 do
            local c=C[r*3+k]
            line(200,PX+CHAN_X[k],CHAN_W[k]);so("ch_"..c,ST.chan[c],CHAN_LABEL[c]);sfill()
        end
        Y=Y+225
    end
    Y=Y+40
    local who=me.slug~="" and short_name(me.name,16) or "your character"
    line(220);so("t_skip",ST.skip);sg(70);st("text","Skip lines "..who.." doesn't understand",58);sfill();Y=Y+240
    rule()
    local any=false
    for _ in pairs(MUTED) do any=true;break end
    line(160);st("accent","PEOPLE HEARD THIS MAP",52,1);sfill()
    if any and not cl_off and #ORDER>0 then sb("unmute_all","UNMUTE ALL") end
    Y=Y+250
    if cl_off then
        tx(PX,Y,CW,"l",2,44,"muted","This game version does not say who is speaking.");Y=Y+170
    elseif #ORDER==0 then
        tx(PX,Y,CW,"l",2,44,"muted","Nobody has spoken since the map started.");Y=Y+170
    else
        local items={}
        for i=#ORDER,1,-1 do items[#items+1]=ORDER[i] end
        list("l_people",items,function(p)
            local m=MUTED[p.key]
            local n=p.lines..(p.lines==1 and " line" or " lines")
            local right=m and ("muted, "..n) or ((p.kind=="npc" and "NPC, " or "")..n)
            local name=t0(p.name,60)
            return m and "muted" or "text",name~="" and name or "Someone",right,"mute",m and "UNMUTE" or "MUTE"
        end,nil,nil,fit(BOTTOM-Y-170,#items))
        Y=Y-20
    end
    tx(PX,Y,CW,"l",2,42,"muted","A muted person never alerts you. Mutes end when the map changes.")
end

local function render()
    redraw_due=false                          -- a pending redraw is now just a second, harmless one
    if not up then return end
    local sub=me.slug~="" and ("Playing "..me.name) or "No character: only the words for everyone"
    D,EN,Y={"SCN1","panel|"..PW.."|"..PH.."|c","title|TEXT ALERTS","sub|"..(clean(sub,96) or "Text Alerts")},{},480
    box(90,440,PW-180,PH-530,BACKING)         -- first: it starts below the host's title and subtitle
    line(220)
    sb("tab_words","WORDS",tab=="words");sg(140);sb("tab_alerts","ALERTS",tab=="alerts");sg(140)
    sb("tab_filters","FILTERS",tab=="filters");sfill()
    Y=Y+250;rule()
    P[tab]()
    local s=status
    if not s then
        if store=="newer" then s={tone="bad",text="Saved by a newer version: changes are not saved."}
        elseif store=="unreadable" then s={tone="bad",text="Saved settings unreadable: changes are not saved."}
        elseif store=="foreign" then s={tone="notice",text="Saved settings unreadable: starting afresh."}
        elseif skipped>0 then s={tone="notice",text=skipped.." saved entries could not be read."} end
    end
    local t=s and clean(s.text,64)
    if t then add("status|"..s.tone.."|"..t) end
    Y=PH-320;line(240,100,PW-200);sfill();sb("host_close","CLOSE")
    up=sf.scene(table.concat(D,"\n")) and true or false
end

-- ---------------------------------------------------------------- what the controls do
-- a character's list, made when it has none yet (nil, "chars" when W.CHARS already have one)
local function ensure_char(slug)
    local c=S.find_char(ST,slug)
    if c then return c end
    if #ST.chars>=W.CHARS then return nil,"chars" end
    c={slug=slug,name=owner_name(slug),words={}}
    ST.chars[#ST.chars+1]=c
    return c
end
-- drop a character list that has no words left
local function prune()
    local keep={}
    for _,c in ipairs(ST.chars) do if #c.words>0 then keep[#keep+1]=c end end
    ST.chars=keep
end
local function has_word(list,word)
    for _,x in ipairs(list) do if W.same(x.word,word) then return true end end
    return false
end
-- a toggle's new state: the detail says it ("on" | "off"); "" (no detail) flips it; any other
-- detail is not a toggle's and changes nothing
local function want(cur,detail)
    if detail=="on" then return true elseif detail=="off" then return false
    elseif detail=="" then return not cur end
    return cur and true or false
end
-- "<a> <n> <rev>" -> a, n, rev; or nil
local function row_detail(detail)
    local f=sf.split(detail," ",4)
    if #f~=3 then return nil end
    local n,rev=tonumber(f[2]),tonumber(f[3])
    if not n or not rev then return nil end
    return f[1],n,rev
end
-- the entry row n of list `key` stood for in the document the click was made on, or nil when
-- that list is not on screen now or has changed since (rule 6: the click is dropped)
local function clicked(key,n,rev)
    local s=EN[key] and SHOWN[key]
    if not s then return nil end
    if s.rev~=rev then set_status("notice","The list had changed: nothing done.");return nil end
    return s.items[n]
end
local function open_char(c)
    if S.find_char(ST,c.slug)~=c or c.slug==me.slug then return end
    view,view_slug,view_name,forget="char",c.slug,c.name,nil
end

local A={}
function A.add()
    local key=cur_key()
    local slug=key=="l_char" and view_slug or nil
    if slug then
        local c=S.find_char(ST,slug)
        if c and #c.words>=W.CHAR then set_status("bad",short_name(c.name,16).."'s list is full: "..W.CHAR.." words.");return end
    elseif #ST.global>=W.GLOBAL then set_status("bad","The everyone list is full: "..W.GLOBAL.." words.");return end
    adding={key=key,slug=slug}
    if not sf.input("add","A word or name to look for","",W.MAX) then adding=nil;set_status("bad","The text box could not open.") end
end
function A.edit()
    local key=cur_key()
    local e=sel_of(key)
    if not e then return end
    editing={list=home(key,e),entry=e,word=e.word}
    if not sf.input("edit","Change this word",e.word,W.MAX) then editing=nil;set_status("bad","The text box could not open.") end
end
function A.del()
    local key=cur_key()
    local e=sel_of(key)
    if not e then return end
    local l=home(key,e)
    table.remove(l,index_of(l,e))
    SEL[key]=nil
    prune();changed(true)
end
function A.back() view,forget="main",nil end
function A.forget() forget=view_slug end
function A.forget_keep() forget=nil end
function A.forget_yes()
    if not forget or forget~=view_slug then return end
    local _,at=S.find_char(ST,view_slug)
    if at then table.remove(ST.chars,at);changed(true) end
    view,forget="main",nil
end
function A.pick()
    local ok,why=sf.sound_pick("alert",ST.path)   -- opens on the sound chosen now
    if not ok then set_status("bad","Sound browser: "..why_text(why)..".") end
end
function A.test()
    if ST.volume==0 then set_status("notice","The volume is 0.");return end
    local ok,why=sf.game_sound(ST.path,ST.volume)
    if not ok then set_status("bad","Sound: "..why_text(why)..".") end
end
function A.default() ST.path=S.DEFAULT_SOUND;changed() end
function A.unmute_all() MUTED={} end
-- quick add (the empty WORDS screen): one part of the character's name, to the everyone list
local function quick(n)
    local word=QUICK[n]
    if not word then return end
    if #ST.global>=W.GLOBAL then set_status("bad","The everyone list is full: "..W.GLOBAL.." words.");return end
    if not S.add(ST.global,word,false,W.GLOBAL) then set_status("bad","That word is already listed.");return end
    SEL.l_words=ST.global[#ST.global];SHOW.l_words=SEL.l_words
    changed(true)
end
-- "Only as <Name>": move the selected word between the everyone list and the played
-- character's own; the selection follows it
local function move_only(detail)
    local e=sel_of("l_words")
    if not e or me.slug=="" then return end
    local c=char_list()
    local in_char=c and index_of(c.words,e) and true or false
    local to_char=want(in_char,detail)
    if to_char==in_char then return end
    local nm=short_name(me.name,16)
    if to_char then
        if c then
            if #c.words>=W.CHAR then set_status("bad",nm.."'s list is full: "..W.CHAR.." words.");return end
            if has_word(c.words,e.word) then set_status("bad",nm.."'s list already has "..e.word..".");return end
        end
        local tc,why=ensure_char(me.slug)
        if not tc then set_status("bad",why=="chars" and "Eight characters have lists: forget one." or "No character to move it to.");return end
        table.remove(ST.global,index_of(ST.global,e))
        tc.words[#tc.words+1]=e
    else
        if #ST.global>=W.GLOBAL then set_status("bad","The everyone list is full: "..W.GLOBAL.." words.");return end
        if has_word(ST.global,e.word) then set_status("bad","The everyone list already has "..e.word..".");return end
        table.remove(c.words,index_of(c.words,e))
        ST.global[#ST.global+1]=e
        prune()
    end
    SEL.l_words=e;SHOW.l_words=e
    changed(true)
end
-- a click on a word row selects it (a second click on the selected row clears the selection)
local function select_row(key,detail)
    local a,n,rev=row_detail(detail)
    if a~="row" then return end
    local e=clicked(key,n,rev)
    if not e or not home(key,e) then return end
    if SEL[key]==e then SEL[key]=nil else SEL[key]=e end
end
-- a row button: detail "<listkey> <n> <rev>"
local function row_button(id,detail)
    local key,n,rev=row_detail(detail)
    if not key or key=="row" then return end
    local e=clicked(key,n,rev)
    if not e then return end
    if key=="l_chars" and id=="open" then open_char(e)
    elseif key=="l_people" and id=="mute" and PPL[e.key]==e then MUTED[e.key]=not MUTED[e.key] or nil end
end
local ROWBTN={open=true,mute=true}
local FLAG={t_sound="sound",t_callout="callout",t_mark="mark",t_flash="flash",t_skip="skip"}
local TABS={words=true,alerts=true,filters=true}
local QID={q1=1,q2=2,q3=3}

local function do_action(id,detail)
    local pre=string.sub(id,1,4)
    if pre=="tab_" then
        local t=string.sub(id,5)
        if TABS[t] then tab=t;forget=nil end
    elseif pre=="col_" then local c=string.sub(id,5);if S.colour(c) then ST.colour=c;changed() end
    elseif id=="ch_all" or id=="ch_none" then
        for _,c in ipairs(S.CHANNELS) do ST.chan[c]=id=="ch_all" end
        changed()
    elseif string.sub(id,1,3)=="ch_" then
        local c=string.sub(id,4)
        if ST.chan[c]~=nil then ST.chan[c]=want(ST.chan[c],detail);changed() end
    elseif FLAG[id] then ST[FLAG[id]]=want(ST[FLAG[id]],detail);changed()
    elseif id=="vol" then
        local v=tonumber(detail)
        if v and v>=0 and v<=100 and v==math.floor(v) then ST.volume=math.floor(v);changed() end
    elseif id=="ins" then
        local e=sel_of(cur_key())
        if e then e.inside=want(e.inside,detail);changed(true) end
    elseif id=="only" then move_only(detail)
    elseif id=="l_words" or id=="l_char" then select_row(id,detail)
    elseif id=="l_chars" then
        local a,n,rev=row_detail(detail)
        local e=a=="row" and clicked(id,n,rev)
        if e then open_char(e) end
    elseif id=="l_people" then   -- a row click on a person does nothing: MUTE is the button
    elseif ROWBTN[id] then row_button(id,detail)
    elseif QID[id] then quick(QID[id])
    elseif A[id] then A[id]() end
end

-- typed text (ui.input): whatever comes back is checked before it is kept
local function typed_add(v)
    local a=adding;adding=nil
    if not a then return end
    local word=W.clean(v)
    if not word then set_status("bad","Nothing usable typed: letters or digits needed.");return end
    local list,max
    if a.slug then
        local c,why=ensure_char(a.slug)
        if not c then set_status("bad",why=="chars" and "Eight characters have lists: forget one." or "No character to add it to.");return end
        list,max=c.words,W.CHAR
    else list,max=ST.global,W.GLOBAL end
    if not S.add(list,word,false,max) then
        prune()
        set_status("bad",#list>=max and ("This list is full: "..max.." words.") or "That word is already listed.")
        return
    end
    SEL[a.key]=list[#list];SHOW[a.key]=list[#list]  -- the new word, selected and scrolled into view
    changed(true)
end
local function typed_edit(v)
    local e=editing;editing=nil
    if not e or not index_of(e.list,e.entry) or e.entry.word~=e.word then return end
    local word=W.clean(v)
    if not word then set_status("bad","Nothing usable typed: letters or digits needed.");return end
    for _,x in ipairs(e.list) do
        if x~=e.entry and W.same(x.word,word) then set_status("bad","That word is already listed.");return end
    end
    e.entry.word=word
    changed(true)
end

return {
    open=function()
        if store=="unreadable" and not touched then load();rebuild() end
        if not me.known and refresh_self() then rebuild() end
        up=true;status=nil;render()
    end,
    close=function() up=false;forget=nil end,
    action=function(id,detail)
        if type(id)~="string" or not EN[id] then return end
        if type(detail)~="string" then detail="" end
        status=nil
        do_action(id,detail)
        flush();render()
    end,
    text=function(id,v)
        if id=="add" then typed_add(v) elseif id=="edit" then typed_edit(v) else return end
        flush();render()
    end,
    text_cancel=function(id) if id=="add" then adding=nil elseif id=="edit" then editing=nil end end,
    chat=on_chat,
    focus=function(state) focus_state=state end,
    self_character=function(slug,name)
        set_me(slug,name)
        -- the character now played is no longer an "other" one: its words are in the main list
        if view=="char" and view_slug==me.slug then view,forget="main",nil end
        -- a renamed character: its list follows the name it is played under now
        local c,nm=char_list(),S.name(name)
        if c and nm and c.name~=nm then c.name=nm;changed();flush() end
        rebuild();render()
    end,
    timer=function(id) if id=="redraw" then render() end end,
    sound_pick=function(id,path)
        if id~="alert" or not W.sound_path(path) then return end
        ST.path=path;changed();flush();render()
    end,
    sound_pick_cancel=function() end,
}
