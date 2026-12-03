-- Text Alerts: the word rules and the matcher. tools/pack_plugin.py pastes this file into
-- client.lua as the local W (the sandbox has no module loader).
--
-- Matching is the runtime's sf.find_words (sfp_runtime.h, THE CHAT SET): native, one call per
-- chat line, with exactly the rule this plugin wants (a word byte is a letter, a digit or any
-- byte >= 0x80; a whole word needs a non-word byte or an edge on both sides; an inside word
-- needs nothing; the longest word at the leftmost start wins; matches never overlap; ASCII
-- case ignored). What is left here is the list side: which words may be kept, and the word
-- array handed to sf.find_words, built once when a list or the character changes (never in a
-- `chat` event).
local W={}
W.MAX=24            -- bytes of one word (the input dialog's limit)
W.GLOBAL=40         -- words in the list that always applies
W.CHAR=24           -- words in one character's list: GLOBAL + CHAR = 64 = SFP_FIND_WORDS, so
                    -- everything that applies goes to sf.find_words in ONE call
W.CHARS=8           -- characters with a list of their own
W.NAME=32           -- bytes of a character name as kept in the settings
W.MARKS=16          -- marks this plugin asks for on one line (SFP_CHAT_MARKS for all plugins)

-- Word characters (sf.find_words's word bytes): letters, digits and every byte >= 0x80.
local WORDCH={}
for b=48,57 do WORDCH[b]=true end
for b=65,90 do WORDCH[b]=true end
for b=97,122 do WORDCH[b]=true end
for b=128,255 do WORDCH[b]=true end

-- A word as the player typed it -> the word to keep, or nil. sf.clean gives printable ASCII
-- without | and ^, single spaces, no space at either end, at most W.MAX bytes; the word must
-- also hold at least one letter or digit (a word of punctuation alone would match everywhere).
-- An apostrophe, a hyphen or a space inside is kept and must then match exactly.
function W.clean(s)
    if type(s)~="string" then return nil end
    local t=sf.clean(s,W.MAX)
    for i=1,#t do
        if WORDCH[string.byte(t,i)] then return t end
    end
    return nil
end
-- A word read back from the settings: exactly a word W.clean keeps unchanged.
function W.valid(s)
    return type(s)=="string" and #s>=1 and #s<=W.MAX and W.clean(s)==s
end
-- The same word, ignoring case (how two entries of one list are compared).
function W.same(a,b) return string.lower(a)==string.lower(b) end

-- A game sound path sf.game_sound and sf.sound_pick accept (SFP_ValidGameSound; they RAISE on
-- anything else): "sound/" then [a-z0-9_/.-], ending .wav or .mp3, at most 64 bytes, no "//",
-- no "/." or "..".
function W.sound_path(s)
    if type(s)~="string" or #s>64 or #s<11 or string.sub(s,1,6)~="sound/" then return false end
    local ext=string.sub(s,-4)
    if ext~=".wav" and ext~=".mp3" then return false end
    local prev=47
    for i=7,#s do
        local b=string.byte(s,i)
        if not ((b>=97 and b<=122) or (b>=48 and b<=57) or b==95 or b==47 or b==46 or b==45) then return false end
        if b==47 and prev==47 then return false end
        if b==46 and (prev==47 or prev==46) then return false end
        prev=b
    end
    return true
end

-- The matcher for some lists of entries {word=, inside=}: the sf.find_words word array (a word
-- in two lists, in any case, goes in once, inside when either entry says so) and the listed
-- spelling of each. At most W.GLOBAL + W.CHAR = 64 entries.
function W.index(lists)
    local words,shown,at={},{},{}
    for _,list in ipairs(lists) do
        for _,e in ipairs(list) do
            local low=string.lower(e.word)
            local k=at[low]
            if not k then
                k=#words+1
                at[low]=k
                words[k]=e.word
                shown[k]=e.word
            end
            if e.inside and type(words[k])=="string" then words[k]={words[k],inside=true} end
        end
    end
    return {words=words,shown=shown,count=#words}
end

-- Every match in text from byte `first` on: a list of {s=, e=, word=} (1-based, inclusive,
-- ascending, never overlapping), at most `limit`; or nil, reason when sf.find_words declines
-- (its per-event work allowance: "rate"). The caller simply does not alert on that line.
function W.find(ix,text,first,limit)
    if ix.count==0 or first>#text then return {} end
    local found,why=sf.find_words(text,ix.words,{from=first,max=limit})
    if not found then return nil,why end
    local out={}
    for k,m in ipairs(found) do out[k]={s=m.s,e=m.e,word=ix.shown[m.i]} end
    return out
end

return W
