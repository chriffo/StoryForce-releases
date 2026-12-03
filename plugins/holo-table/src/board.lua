-- Holo Table helpers shared by client.lua and server.lua (bundled into both as B).
--
-- The sandbox has string.byte/char/sub/lower/upper, math.floor/ceil/abs/min/max and
-- table.concat/insert/remove, but no string.find / format / patterns and no math.sqrt, and
-- every event has a hard budget of 100,000 Lua instructions. So nothing here loops over a
-- whole board document: rows travel as opaque canonical strings (the native sf.board_row /
-- sf.board_parse / sf.board_rechart codecs validate and transform them), and every loop below
-- is bounded by a short field (a request header, a name, a roster, a marks list, one row).
local B={}
B.LIMIT=1000000000            -- sequence, board id and revision bound (SFP_BOARD_ID_MAX)
B.OBJECTS=48                  -- SFP_BOARD_OBJECTS
B.MEMBERS=8
B.SPAN_MIN,B.SPAN_MAX=256,65536
B.WORLD=131072                -- SFP_BOARD_WORLD_MAX
B.INK=12800                   -- SFP_BOARD_INK_LIMIT: one HBW1 document (FORMAT.md *Ink*)
B.PIPE,B.SEMI,B.COMMA=124,59,44

-- Split s on the byte sep into at most max fields; the LAST field keeps the remainder, so
-- the scan stops at the (max-1)th separator. The cost is bounded by where the separators are,
-- which lets a caller put a long opaque field (rows) last and never walk it.
function B.split(s,sep,max)
    local out,start,n=nil,1,0
    out={}
    if type(s)~="string" then return out end
    for i=1,#s do
        if string.byte(s,i)==sep then
            n=n+1;out[n]=string.sub(s,start,i-1);start=i+1
            if n==max-1 then break end
        end
    end
    out[n+1]=string.sub(s,start)
    return out
end
-- Canonical non-negative decimal 0..max (no sign, no leading zero, at most 10 digits).
function B.uint(s,max)
    if type(s)~="string" then return nil end
    local n=#s
    if n<1 or n>10 or (n>1 and string.byte(s,1)==48) then return nil end
    local v=0
    for i=1,n do local c=string.byte(s,i);if c<48 or c>57 then return nil end;v=v*10+c-48 end
    if v>max then return nil end
    return v
end
-- Canonical signed decimal lo..hi ("-0" and "+1" are refused).
function B.int(s,lo,hi)
    if type(s)~="string" then return nil end
    local neg=string.byte(s,1)==45
    local v=B.uint(neg and string.sub(s,2) or s,B.LIMIT)
    if not v or (neg and v==0) then return nil end
    if neg then v=-v end
    if v<lo or v>hi then return nil end
    return v
end
local function title_char(c)
    return (c>=65 and c<=90) or (c>=97 and c<=122) or (c>=48 and c<=57) or c==32 or c==45 or c==46 or c==95
end
-- The board title rule (SFP_BoardTitle): 1..max of [A-Za-z0-9 _.-] with one non-space.
function B.title(s,max)
    if type(s)~="string" or #s<1 or #s>max then return false end
    local visible=false
    for i=1,#s do
        local c=string.byte(s,i)
        if not title_char(c) then return false end
        if c~=32 then visible=true end
    end
    return visible
end
-- Text squeezed into the title charset. Every other byte is DROPPED (clean, for names that
-- arrive from the game) or becomes a SPACE (sanitize, for text a player typed, so "N/E gate"
-- reads "N E gate" rather than "NE gate"); runs of spaces collapse, no leading/trailing space,
-- at most max bytes. Only the first 64 bytes are examined. Returns fallback (or nil) when
-- nothing usable is left. The result is also a valid SCN1 text field (printable, no | or ^,
-- no edge spaces).
local function squeeze(s,max,fallback,space)
    if type(s)~="string" then return fallback end
    local out,n="",#s
    if n>64 then n=64 end
    for i=1,n do
        local c=string.byte(s,i)
        if not title_char(c) then c=space and 32 or nil end
        if c and not (c==32 and (out=="" or string.byte(out,#out)==32)) then
            out=out..string.char(c)
            if #out>=max then break end
        end
    end
    while #out>0 and string.byte(out,#out)==32 do out=string.sub(out,1,#out-1) end
    if out=="" then return fallback end
    return out
end
function B.clean(s,max,fallback) return squeeze(s,max,fallback,false) end
function B.sanitize(s,max,fallback) return squeeze(s,max,fallback,true) end
-- The id at the front of a canonical row ("17,t,...") without walking the row.
function B.rowid(row)
    if type(row)~="string" then return nil end
    for i=1,8 do
        local c=string.byte(row,i)
        if c==44 then return B.uint(string.sub(row,1,i-1),1000000) end
        if not c then return nil end
    end
    return nil
end
-- The type byte of a canonical row: "t" "a" "l" "s".
function B.rowtype(row)
    local id=B.rowid(row);if not id then return nil end
    local k=#tostring(id)+2
    return string.sub(row,k,k)
end
-- Join a list of strings with sep (table.concat is native and charged per element).
function B.join(list,sep) return table.concat(list,sep) end
-- A canonical map name: 1..48 of [a-z0-9_/-] (SFP_BoardMapName's output).
function B.map(s)
    if type(s)~="string" or #s<1 or #s>48 then return false end
    for i=1,#s do
        local c=string.byte(s,i)
        if not ((c>=97 and c<=122) or (c>=48 and c<=57) or c==95 or c==47 or c==45) then return false end
    end
    return true
end
-- A loaded map's path ("maps/mp/ffa3.bsp") as the canonical chart name ("mp/ffa3"), or nil.
function B.mapfile(path)
    if type(path)~="string" or #path>128 then return nil end
    local s=string.lower(path)
    if string.sub(s,1,5)=="maps/" then s=string.sub(s,6) end
    if string.sub(s,-4)==".bsp" then s=string.sub(s,1,#s-4) end
    if not B.map(s) then return nil end
    return s
end
-- A chart field ("-" or map,cx,cy,z,span, already canonical) into numbers, or nil for "-".
function B.chart(s)
    if type(s)~="string" or s=="-" or #s>96 then return nil end
    local f=B.split(s,44,6)
    if #f~=5 then return nil end
    local c={map=f[1],cx=B.int(f[2],-B.WORLD,B.WORLD),cy=B.int(f[3],-B.WORLD,B.WORLD),
        z=B.int(f[4],-B.WORLD,B.WORLD),span=B.uint(f[5],B.SPAN_MAX)}
    if c.map=="" or not c.cx or not c.cy or not c.z or not c.span or c.span<B.SPAN_MIN then return nil end
    return c
end
function B.chart_text(c) return c.map..","..c.cx..","..c.cy..","..c.z..","..c.span end
function B.clampw(v) if v<-B.WORLD then return -B.WORLD elseif v>B.WORLD then return B.WORLD end;return v end
function B.clamps(v) if v<B.SPAN_MIN then return B.SPAN_MIN elseif v>B.SPAN_MAX then return B.SPAN_MAX end;return v end
-- a / b rounded half away from zero (b > 0), integers only.
function B.divr(a,b)
    if a>=0 then return (2*a+b)//(2*b) end
    return -((-2*a+b)//(2*b))
end
-- World XY to board 0..1000 (FORMAT.md, sfp_board.h): integer maths only, nil outside.
function B.project(c,wx,wy)
    local d=2*c.span
    local x=((wx-c.cx)*2000+c.span*1000)//d
    local y=((c.cy-wy)*2000+c.span*1000)//d
    if x<0 or x>1000 or y<0 or y>1000 then return nil end
    return x,y
end
-- The chart after a pan of dx,dy board units (content dragged right/down = positive): the
-- world under the pointer stays under it, so the centre moves the other way. nil = no change.
function B.pan(c,dx,dy)
    local cx=B.clampw(c.cx-B.divr(dx*c.span,1000))
    local cy=B.clampw(c.cy+B.divr(dy*c.span,1000))
    if cx==c.cx and cy==c.cy then return nil end
    return {map=c.map,cx=cx,cy=cy,z=c.z,span=c.span}
end
-- The chart after one wheel notch at board point x,y: the span halves (in, dir 1) or doubles
-- (out), clamped 256..65536, and the world point under x,y stays where it is:
-- cx' = cx + (x-500)(span-span')/1000, cy' = cy - (y-500)(span-span')/1000, rounded once.
function B.zoom(c,dir,x,y)
    local s=B.clamps(dir>0 and c.span//2 or c.span*2)
    if s==c.span then return nil end
    local d=c.span-s
    return {map=c.map,cx=B.clampw(c.cx+B.divr((x-500)*d,1000)),cy=B.clampw(c.cy-B.divr((y-500)*d,1000)),z=c.z,span=s}
end
-- Integer square root (floor), Newton's method on integers.
function B.isqrt(n)
    if n<2 then return n end
    local x=n;local y=(x+1)//2
    while y<x do x=y;y=(x+n//x)//2 end
    return x
end
-- The world distance between two board points on chart c, in whole units (rounded).
function B.measure(c,x1,y1,x2,y2)
    local dx,dy=(x2-x1)*c.span,(y2-y1)*c.span       -- board units x span: world units x 1000
    local r=B.isqrt(dx*dx+dy*dy)
    return (r+500)//1000
end
-- Auto labels: n as a number ("7") or letters ("A".."Z", "AA".."ZZ"; nil past 702).
function B.letters(n)
    if n<1 or n>702 then return nil end
    if n<=26 then return string.char(64+n) end
    n=n-27
    return string.char(65+n//26)..string.char(65+n%26)
end
-- The number a letters label stands for (inverse of B.letters), or nil.
function B.unletters(s)
    if type(s)~="string" then return nil end
    local a,b=string.byte(s,1),string.byte(s,2)
    if #s==1 and a>=65 and a<=90 then return a-64 end
    if #s==2 and a>=65 and a<=90 and b>=65 and b<=90 then return 27+(a-65)*26+(b-65) end
    return nil
end
-- INK (FORMAT.md *Ink*): every object is an ENTRY "<home>~<row>", the row in the board
-- coordinates of the chart it was drawn on. The scan stops at the '~' (a home is at most 96
-- bytes), so the row is never walked. Returns home, row (nil, nil when there is no '~').
function B.entry(e)
    local f=B.split(e,126,2)
    if #f~=2 then return nil,nil end
    return f[1],f[2]
end
-- A table that had no chart ("-") and gets one: ink drawn before it (home "-") is homed on the
-- new chart, exactly where it was on the board, as the native re-chart always kept it. Server
-- and clients run it on the same transition, so their entries stay identical.
function B.rehome1(e,new)
    if string.sub(e,1,2)=="-~" then return new..string.sub(e,2) end
    return e
end
function B.rehome(ents,old,new)
    if old~="-" or new=="-" then return ents end
    local out={}
    for i,e in ipairs(ents) do out[i]=B.rehome1(e,new) end
    return out
end
-- A marks list as sf.board_marks accepts it ("" or 1..8 "x,y,colour,label" joined by ';').
function B.marks(s)
    if type(s)~="string" or #s>320 then return false end
    if s=="" then return true end
    local rows=B.split(s,59,9)
    if #rows>8 then return false end
    for _,r in ipairs(rows) do
        local f=B.split(r,44,4)
        if #f~=4 or not B.uint(f[1],1000) or not B.uint(f[2],1000) then return false end
        local c=B.uint(f[3],5)
        if not c or c<1 or not B.title(f[4],20) then return false end
    end
    return true
end
return B
