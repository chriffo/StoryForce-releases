-- Miraluka Vision: small helpers (bundled into client.lua by tools/pack_plugin.py; the
-- sandbox has no module loader, no string.format and no string patterns).
local C={}
-- Split s on one separator byte; empty fields are kept.
function C.split(s,sep)
    local out,a,b={},1,string.byte(sep)
    for i=1,#s do
        if string.byte(s,i)==b then out[#out+1]=string.sub(s,a,i-1);a=i+1 end
    end
    out[#out+1]=string.sub(s,a)
    return out
end
-- A canonical non-negative decimal (no sign, no leading zero) up to max, else nil.
function C.uint(s,max)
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
-- Clamp an integer into lo..hi.
function C.clamp(n,lo,hi)
    if n<lo then return lo end
    if n>hi then return hi end
    return n
end
-- Two uppercase hex digits of 0..255 (scene tones are RRGGBB, uppercase).
local HEX="0123456789ABCDEF"
function C.hex2(n)
    n=C.clamp(n,0,255)
    local hi,lo=n//16,n%16
    return string.sub(HEX,hi+1,hi+1)..string.sub(HEX,lo+1,lo+1)
end
return C
