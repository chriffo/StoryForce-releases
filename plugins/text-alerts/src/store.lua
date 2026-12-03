-- Text Alerts: the settings (storage.local: sf.data scope "profile", key "settings", the file
-- plugin-data/text_alerts/profile/settings.json). tools/pack_plugin.py pastes this file into
-- client.lua as the local S, after W.
--
-- FORMAT 3 (written by 0.5.0): one table, what S.save builds and S.load reads.
--   format    3
--   sound, callout, mark, flash, skip     booleans (the NA2 alerts and flags switches)
--   volume    integer 0..100;  colour  one character [0-9a-zA-Z];  path  a game sound path
--   channels  {say=, me=, ...}: a boolean for every one of S.CHANNELS
--   global    {{<word>, <inside>}, ...}                   at most W.GLOBAL pairs
--   chars     {{slug=, name=, words={{<word>, <inside>}, ...}}, ...}   at most W.CHARS lists of
--             1..W.CHAR pairs
-- A word is a {word, inside} PAIR, not a {word=, inside=} table, to keep the largest settings
-- under the store's 16384 bytes: words and names may be all '"' and '\' (sf.clean keeps both, JSON
-- doubles them), which makes the worst case 14849 bytes as pairs and 18561 as tables.
-- READING is tolerant field by field: a field of the wrong type keeps its default, an entry that
-- does not validate (or is past its list's limit, or already in it) is left out, and each counts
-- as a part that could not be read; the rest is kept and the next save drops them. A format above
-- 3 is a newer version's: defaults, NEVER saved over. No format, or anything not a table, is not
-- ours: defaults, and the next save replaces it.
--
-- THE OLD TEXT (formats 1 and 2, written by 0.1.0 .. 0.4.0 to settings.dat): the host's one-time
-- upgrade moved it into the same key as a string, so a string is read with S.decode below once,
-- and the next save writes format 3. Lines separated by "\n", no trailing newline, printable
-- ASCII only. The first line is the version; the rest may come in any order except that `w` lines
-- belong to the `c` line before them.
--   NA2
--   alerts <sound 0|1> <bigword 0|1> <highlight 0|1> <volume 0..100> <colour>
--   flags <flash 0|1> <skip 0|1>          NA2: flash the taskbar while the game is in the
--                                         background; skip lines the character did not understand
--   sound <game sound path>
--   channels <12 digits 0|1, in the order of S.CHANNELS>
--   g <inside 0|1> <word>                 a word of the list that always applies
--   c <character> <name>                  a character's list starts (character [A-Za-z0-9_-]{1,32})
--   w <inside 0|1> <word>                 a word of that character's list
-- Numbers are canonical decimals. colour is one character [0-9a-zA-Z]. A word is what W.clean
-- keeps (1..24 bytes); a name is scene text of 1..32 bytes.
--
-- NA2 is NA1 plus the `flags` line; both are read (NA1 has no `flags` line: both switches start
-- off). Read tolerantly line by line: a line that does not parse, a word past its list's limit
-- or already in that list, a `w` with no `c` before it, a second `c` for the same character
-- (and its words) are left out and counted, and the rest is kept. A first line that is not
-- NA<number> is not ours; NA3 or higher in this text form is a newer version's (never saved over).
-- (0.1.0 allowed 48 global words; a 0.1.0 file with more than 40 keeps the first 40 and counts
-- the rest as lines that could not be read, so the next save drops them)
-- What is NOT here: the PEOPLE tab's mutes. A speaker key lives only as long as the game's
-- client side (a map change or vid_restart starts the keys again), so a saved key would name
-- someone else next time.
local S={}
S.FORMAT=3              -- the table this version writes; a higher one is a newer version's
S.OLDEST,S.NEWEST=1,2   -- the old text: NA1 .. NA2 are read
S.DEFAULT_SOUND="sound/interface/update.mp3"
S.CHANNELS={"say","me","tell","team","ooc","com","whisper","shout","npc","dn","roll","other"}

function S.defaults()
    local chan={}
    for _,c in ipairs(S.CHANNELS) do chan[c]=true end
    return {sound=true,callout=true,mark=true,volume=80,colour="3",path=S.DEFAULT_SOUND,
            flash=false,skip=false,chan=chan,global={},chars={}}
end

local function bit(s) if s=="1" then return true elseif s=="0" then return false end return nil end
-- canonical 0..max
local function uint(s,max)
    if type(s)~="string" or #s<1 or #s>3 or (#s>1 and string.byte(s,1)==48) then return nil end
    local n=0
    for i=1,#s do
        local b=string.byte(s,i)
        if b<48 or b>57 then return nil end
        n=n*10+b-48
    end
    if n>max then return nil end
    return n
end
-- one character [0-9a-zA-Z]: what sf.chat_mark and sf.callout accept as a colour code
function S.colour(s)
    if type(s)~="string" or #s~=1 then return false end
    local b=string.byte(s)
    return (b>=48 and b<=57) or (b>=65 and b<=90) or (b>=97 and b<=122)
end
-- a character as a list key: [A-Za-z0-9_-]{1,32}. sf.self() may also say "" (none) or "*extra"
-- (the disposable extra), which get no list of their own.
function S.slug(s)
    if type(s)~="string" or #s<1 or #s>32 then return false end
    for i=1,#s do
        local b=string.byte(s,i)
        if not ((b>=48 and b<=57) or (b>=65 and b<=90) or (b>=97 and b<=122) or b==95 or b==45) then return false end
    end
    return true
end
-- a character's name as shown and kept: scene text, 1..W.NAME bytes, or nil
function S.name(s)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,W.NAME)
    if t=="" then return nil end
    return t
end

-- add an entry to a list unless it is full or already holds the word; true when added. `set`
-- (the lowered words already in the list) makes the check one lookup: decode reads up to 240
-- words in one event, where comparing each with every other would cost tens of thousands of
-- instructions.
function S.add(list,word,inside,max,set)
    if #list>=max then return false end
    if set then
        local low=string.lower(word)
        if set[low] then return false end
        set[low]=true
    else
        for _,e in ipairs(list) do if W.same(e.word,word) then return false end end
    end
    list[#list+1]={word=word,inside=inside}
    return true
end
function S.find_char(st,slug)
    for i,c in ipairs(st.chars) do if c.slug==slug then return c,i end end
    return nil
end

-- text -> settings, state, skipped lines. state "ok" (ours, or nothing saved yet), "foreign"
-- (not this plugin's format: defaults), "newer" (a later version wrote it: defaults, read only).
function S.decode(text)
    local st=S.defaults()
    if type(text)~="string" or text=="" then return st,"ok",0 end
    local lines=sf.split(text,"\n")
    local head=lines[1]
    local v=string.sub(head,1,2)=="NA" and uint(string.sub(head,3),999)
    if not v or v<S.OLDEST then return st,"foreign",0 end
    if v>S.NEWEST then return st,"newer",0 end
    local bad,cur,seen,gset,cset=0,nil,{},{},nil
    for k=2,#lines do
        local line=lines[k]
        local tag=string.sub(line,1,2)
        local ok=false
        if tag=="g " or tag=="w " then
            local inside,word=bit(string.sub(line,3,3)),string.sub(line,5)
            if inside~=nil and string.sub(line,4,4)==" " and W.valid(word) then
                if tag=="g " then ok=S.add(st.global,word,inside,W.GLOBAL,gset)
                elseif cur then ok=S.add(cur.words,word,inside,W.CHAR,cset) end
            end
        elseif tag=="c " then
            cur=nil
            local f=sf.split(string.sub(line,3)," ",2)
            local name=f[2] and S.name(f[2])
            if name and name==f[2] and S.slug(f[1]) and not seen[f[1]] and #st.chars<W.CHARS then
                seen[f[1]]=true
                cur,cset={slug=f[1],name=name,words={}},{}
                st.chars[#st.chars+1]=cur
                ok=true
            end
        else
            local f=sf.split(line," ",7)
            if f[1]=="alerts" and #f==6 then
                local a,b,c,v=bit(f[2]),bit(f[3]),bit(f[4]),uint(f[5],100)
                if a~=nil and b~=nil and c~=nil and v and S.colour(f[6]) then
                    st.sound,st.callout,st.mark,st.volume,st.colour=a,b,c,v,f[6]
                    ok=true
                end
            elseif f[1]=="flags" and #f==3 then
                local a,b=bit(f[2]),bit(f[3])
                if a~=nil and b~=nil then st.flash,st.skip=a,b;ok=true end
            elseif f[1]=="sound" and #f==2 and W.sound_path(f[2]) then
                st.path=f[2];ok=true
            elseif f[1]=="channels" and #f==2 and #f[2]==#S.CHANNELS then
                local chan={}
                ok=true
                for i,c in ipairs(S.CHANNELS) do
                    local v=bit(string.sub(f[2],i,i))
                    if v==nil then ok=false end
                    chan[c]=v
                end
                if ok then st.chan=chan end
            end
        end
        if not ok then bad=bad+1 end
    end
    -- a character list whose words were all left out is not kept
    local keep={}
    for _,c in ipairs(st.chars) do if #c.words>0 then keep[#keep+1]=c end end
    st.chars=keep
    return st,"ok",bad
end

-- {word, inside} pairs -> list entries (S.add's rules); the pairs left out
local function pairs_into(list,src,max,set)
    if type(src)~="table" then return 1 end
    local bad=0
    for _,e in ipairs(src) do
        if not (type(e)=="table" and W.valid(e[1]) and type(e[2])=="boolean" and S.add(list,e[1],e[2],max,set)) then bad=bad+1 end
    end
    return bad
end
-- a format 3 table -> settings, state, skipped parts (see FORMAT 3)
function S.load(t)
    local st=S.defaults()
    local f=type(t)=="table" and t.format
    if type(f)~="number" then return st,"foreign",0 end
    if f>S.FORMAT then return st,"newer",0 end
    if f~=S.FORMAT then return st,"foreign",0 end
    local bad=0
    for _,k in ipairs({"sound","callout","mark","flash","skip"}) do
        if type(t[k])=="boolean" then st[k]=t[k] else bad=bad+1 end
    end
    local v=t.volume
    if type(v)=="number" and v>=0 and v<=100 and v==math.floor(v) then st.volume=math.floor(v) else bad=bad+1 end
    if S.colour(t.colour) then st.colour=t.colour else bad=bad+1 end
    if W.sound_path(t.path) then st.path=t.path else bad=bad+1 end
    if type(t.channels)=="table" then
        for _,c in ipairs(S.CHANNELS) do
            if type(t.channels[c])=="boolean" then st.chan[c]=t.channels[c] else bad=bad+1 end
        end
    else bad=bad+1 end
    bad=bad+pairs_into(st.global,t.global,W.GLOBAL,{})
    local seen={}
    if type(t.chars)=="table" then
        for _,c in ipairs(t.chars) do
            local name=type(c)=="table" and S.name(c.name)
            if name and name==c.name and S.slug(c.slug) and not seen[c.slug] and #st.chars<W.CHARS then
                seen[c.slug]=true
                local cur={slug=c.slug,name=name,words={}}
                bad=bad+pairs_into(cur.words,c.words,W.CHAR,{})
                -- a character list whose words were all left out is not kept
                if #cur.words>0 then st.chars[#st.chars+1]=cur end
            else bad=bad+1 end
        end
    else bad=bad+1 end
    return st,"ok",bad
end
-- settings -> the format 3 table
function S.save(st)
    local function list(src) local out={};for i,e in ipairs(src) do out[i]={e.word,e.inside==true} end;return out end
    local chan,chars={},{}
    for _,c in ipairs(S.CHANNELS) do chan[c]=st.chan[c]==true end
    for _,c in ipairs(st.chars) do
        if #c.words>0 then chars[#chars+1]={slug=c.slug,name=c.name,words=list(c.words)} end
    end
    return {format=S.FORMAT,sound=st.sound==true,callout=st.callout==true,mark=st.mark==true,volume=st.volume,
        colour=st.colour,path=st.path,flash=st.flash==true,skip=st.skip==true,channels=chan,global=list(st.global),chars=chars}
end

return S
