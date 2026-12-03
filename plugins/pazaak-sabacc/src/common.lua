local C = {}
function C.split(s, separator)
    local out, start = {}, 1
    for i=1,#s do
        if string.sub(s,i,i)==separator then out[#out+1]=string.sub(s,start,i-1);start=i+1 end
    end
    out[#out+1]=string.sub(s,start)
    return out
end
function C.join(items, separator)
    local s=""
    for i=1,#items do s=s..(i>1 and separator or "")..tostring(items[i]) end
    return s
end
function C.uint(s, max)
    if type(s)~="string" or #s<1 or #s>10 then return nil end
    for i=1,#s do local b=string.byte(s,i);if b<48 or b>57 then return nil end end
    local n=tonumber(s)
    if n>max or tostring(n)~=s then return nil end
    return n
end
function C.fields(s)
    local out={}
    for _,line in ipairs(C.split(s,"\n")) do
        local p=C.split(line,"=")
        if #p~=2 or out[p[1]]~=nil then return nil end
        out[p[1]]=p[2]
    end
    return out
end
function C.copy(a) local b={};for i=1,#a do b[i]=a[i] end;return b end
function C.remove(a,i)
    local v=a[i]
    for j=i,#a-1 do a[j]=a[j+1] end
    a[#a]=nil
    return v
end
function C.sum(a) local n=0;for _,v in ipairs(a) do n=n+v end;return n end
function C.abs(n) return n<0 and -n or n end
function C.shuffle(a, rng)
    for i=#a,2,-1 do local j=rng(i);a[i],a[j]=a[j],a[i] end
    return a
end
-- A display name safe inside every wire field: printable ASCII without ^ = | , and no leading,
-- trailing or doubled spaces, 1..24 characters; "Player" when nothing usable remains. The input
-- is examined for at most 64 bytes, so the cost is bounded whatever the host passes.
function C.safe_name(s)
    local out,n=""
    for i=1,(#s<64 and #s or 64) do
        local b=string.byte(s,i)
        if b>32 and b<=126 and b~=94 and b~=61 and b~=124 and b~=44 then
            if n then if #out>=23 then break end;out=out.." ";n=nil end
            out=out..string.char(b);if #out>=24 then break end
        elseif b==32 and out~="" then n=true end
    end
    return out=="" and "Player" or out
end
-- CUSTOM PAZAAK SIDE DECKS (RULES.md). A card is a number (+1..+6, -1..-6) or a flip card
-- "f1".."f6" (its sign is chosen when it is played). Its sort rank: plus 1..6, minus 7..12,
-- flip 13..18; the same rank is the same card, so "at most two of any one card" counts ranks.
function C.rank(c) if type(c)=="string" then return 12+(C.uint(string.sub(c,2),6) or 0) elseif c>0 then return c end;return 6-c end
local function of_rank(k) if k<=6 then return k elseif k<=12 then return 6-k end;return "f"..(k-12) end
C.of_rank=of_rank
-- One wire token ("3", "-4", "f2") as a card, or nil.
function C.card(s)
    if type(s)~="string" then return nil end
    local f,neg=string.sub(s,1,1)=="f",string.sub(s,1,1)=="-"
    local n=C.uint((f or neg) and string.sub(s,2) or s,6)
    if not n or n<1 then return nil end
    if f then return "f"..n end
    return neg and -n or n
end
-- A list of cards checked against the deck rules: the deck sorted plus, minus, flip, or nil and
-- the refusal code (deck_size, deck_copies, deck_flips).
function C.deck(list)
    if #list~=10 then return nil,"deck_size" end
    local count,flips={},0
    for _,c in ipairs(list) do
        local k=C.rank(c);count[k]=(count[k] or 0)+1
        if count[k]>2 then return nil,"deck_copies" end
        if k>12 then flips=flips+1 end
    end
    if flips>2 then return nil,"deck_flips" end
    local out={}
    for k=1,18 do for _=1,count[k] or 0 do out[#out+1]=of_rank(k) end end
    return out
end
-- A comma list of tokens (the wire and the saved form) as a checked deck, or nil and a code.
function C.parse_deck(s)
    if type(s)~="string" or #s>40 then return nil,"bad_deck" end
    local list=C.split(s,",")
    for i,t in ipairs(list) do list[i]=C.card(t);if not list[i] then return nil,"bad_deck" end end
    return C.deck(list)
end
return C
