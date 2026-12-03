local R = {}
-- Game rules only (RULES.md is the authority). Reasons and refusals are machine codes; the
-- client formats text. Every index argument is validated here with C.uint bounds.
R.presets={balanced={-5,-4,-3,-2,-1,1,2,3,4,5},positive={1,1,2,2,3,3,4,4,5,5},negative={-1,-1,-2,-2,-3,-3,-4,-4,-5,-5}}
local function draw(g) return C.remove(g.deck,#g.deck) end
local function p_end(g,winner,reason)
    g.winner=winner;g.reason=reason;g.turn=0;g.phase="between";g.ready={false,false}
    if winner>0 then g.wins[winner]=g.wins[winner]+1 end
    if winner>0 and g.wins[winner]>=3 then g.phase="finished";g.match_winner=winner end
end
local function p_compare(g)
    local a,b=C.sum(g.boards[1]),C.sum(g.boards[2])
    p_end(g,a==b and 0 or (a>b and 1 or 2),a==b and "tie" or "higher")
end
local p_turn
local function p_advance(g,seat)
    if g.stood[1] and g.stood[2] then p_compare(g);return end
    local next_seat=3-seat
    if g.stood[next_seat] then next_seat=seat end
    p_turn(g,next_seat)
end
p_turn=function(g,seat)
    g.turn=seat;g.used=false
    local b=g.boards[seat];b[#b+1]=draw(g)
    local total=C.sum(b)
    if #b==9 then p_end(g,total<=20 and seat or 3-seat,total<=20 and "nine" or "bust");return end
    if total==20 then g.stood[seat]=true;p_advance(g,seat) end
end
function R.pazaak_set(g)
    g.round=g.round+1;g.boards={{},{}};g.flips={{},{}};g.sides={{},{}};g.stood={false,false};g.phase="play";g.ready={false,false};g.winner=0;g.reason=""
    g.deck={};for i=1,4 do for v=1,10 do g.deck[#g.deck+1]=v end end;C.shuffle(g.deck,g.rng)
    local first=(g.first+g.round)%2+1
    p_turn(g,first)
end
-- decks[seat]: a preset name or a ten-card list (numbers and "f<n>" flip cards, already checked
-- with C.deck). Four cards of each are dealt at random for the whole match.
function R.pazaak(rng,decks)
    local g={game="pazaak",rng=rng,wins={0,0},hands={{},{}},round=0,first=rng(2),match_winner=0}
    for seat=1,2 do
        local d=decks[seat];if type(d)~="table" then d=R.presets[d or "balanced"] end
        local deck=C.shuffle(C.copy(d),rng)
        for i=1,4 do g.hands[seat][i]=C.remove(deck,#deck) end
    end
    R.pazaak_set(g);return g
end
function R.p_action(g,seat,action,arg)
    if g.phase~="play" or seat~=g.turn then return false,"not_your_turn" end
    local b=g.boards[seat]
    if action=="side" then
        -- "n" plays side card n; a flip card needs its sign: "n+" or "n-".
        local sign=string.sub(arg,-1);local flip=sign=="+" or sign=="-"
        local index=C.uint(flip and string.sub(arg,1,-2) or arg,4)
        local card=index and index>=1 and g.hands[seat][index]
        if g.used or not card or #b>=9 or flip~=(type(card)=="string") then return false,"bad_card" end
        C.remove(g.hands[seat],index);g.used=true;g.sides[seat][#b+1]=true
        if flip then card=C.uint(string.sub(card,2),6)*(sign=="-" and -1 or 1);g.flips[seat][#b+1]=true end
        b[#b+1]=card
        local total=C.sum(b)
        if #b==9 then p_end(g,total<=20 and seat or 3-seat,total<=20 and "nine" or "bust")
        elseif total==20 then g.stood[seat]=true;p_advance(g,seat) end
    elseif action=="stand" or action=="end" then
        local total=C.sum(b)
        if total>20 then p_end(g,3-seat,"bust")
        elseif g.stood[3-seat] and total>C.sum(g.boards[3-seat]) then p_end(g,seat,"higher")
        else if action=="stand" then g.stood[seat]=true end;p_advance(g,seat) end
    else return false,"bad_action" end
    return true
end

local special={0,-2,-8,-11,-13,-14,-15,-17}
local special_names={"Idiot","Queen of Air and Darkness","Endurance","Balance","Demise","Moderation","Evil One","Star"}
function R.value(id)
    if id<=60 then return (id-1)%15+1 end
    return special[(id-61)%8+1]
end
function R.card_name(id)
    if id<=60 then
        local v=R.value(id);local suit=1
        while id>15 do id=id-15;suit=suit+1 end
        return ({"Sabers","Staves","Flasks","Coins"})[suit].." "..v
    end
    return special_names[(id-61)%8+1].." "..R.value(id)
end
function R.s_total(hand) local n=0;for _,id in ipairs(hand) do n=n+R.value(id) end;return n end
function R.rank(hand)
    local total=R.s_total(hand)
    if #hand==3 then
        local seen={};for _,id in ipairs(hand) do seen[R.value(id)]=true end
        if seen[0] and seen[2] and seen[3] then return 3,0,0 end
    end
    if total==0 or C.abs(total)>23 then return 0,0,0 end
    return C.abs(total)==23 and 2 or 1,C.abs(total),total>0 and 1 or 0
end
function R.compare(a,b)
    local ar,av,as=R.rank(a);local br,bv,bs=R.rank(b)
    if ar~=br then return ar>br and 1 or 2 end
    if av~=bv then return av>bv and 1 or 2 end
    if as~=bs then return as>bs and 1 or 2 end
    return 0
end
local function pay(g,seat,n,pot)
    if n>g.chips[seat] then n=g.chips[seat] end
    g.chips[seat]=g.chips[seat]-n;g[pot]=g[pot]+n
end
local function split_pot(g,pot)
    local amount=g[pot];local half=amount//2
    g.chips[1]=g.chips[1]+half;g.chips[2]=g.chips[2]+half
    g.chips[g.lead]=g.chips[g.lead]+amount%2;g[pot]=0
end
local function award(g,pot,winner)
    if winner==0 then split_pot(g,pot) else g.chips[winner]=g.chips[winner]+g[pot];g[pot]=0 end
end
local function s_match(g)
    split_pot(g,"pot");split_pot(g,"sabacc_pot")
    g.match_winner=g.chips[1]==g.chips[2] and 0 or (g.chips[1]>g.chips[2] and 1 or 2);g.phase="finished"
end
local function s_finish(g,winner,reason,folded)
    g.winner=winner;g.reason=reason;g.phase="between";g.turn=0;g.ready={false,false};g.reveal=not folded
    if not folded then
        for i=1,2 do local rank=R.rank(g.hands[i]);if rank==0 then pay(g,i,1,"sabacc_pot") end end
        if g.caller and winner~=g.caller then pay(g,g.caller,1,"sabacc_pot") end
        if R.rank(g.hands[1])==0 and R.rank(g.hands[2])==0 then g.sabacc_pot=g.sabacc_pot+g.pot;g.pot=0
        else
            award(g,"pot",winner)
            if (winner==0 and R.rank(g.hands[1])>=2) or (winner>0 and R.rank(g.hands[winner])>=2) then award(g,"sabacc_pot",winner) end
        end
    else award(g,"pot",winner) end
    if winner>0 then g.wins[winner]=g.wins[winner]+1 end
    if g.hand_number>=5 or g.chips[1]<2 or g.chips[2]<2 then s_match(g) end
end
local function s_draw(g)
    if #g.deck==0 then g.deck=C.shuffle(g.discards,g.rng);g.discards={} end
    return draw(g)
end
function R.shift(g)
    g.dice={g.rng(6),g.rng(6)};g.shifted=g.dice[1]==g.dice[2]
    if not g.shifted then return end
    local pool=C.copy(g.deck)
    for _,id in ipairs(g.discards) do pool[#pool+1]=id end
    for seat=1,2 do for i,id in ipairs(g.hands[seat]) do if i~=g.locked[seat] then pool[#pool+1]=id end end end
    g.deck=C.shuffle(pool,g.rng);g.discards={}
    for seat=1,2 do for i=1,#g.hands[seat] do if i~=g.locked[seat] then g.hands[seat][i]=s_draw(g) end end end
end
local function s_betting(g)
    g.phase="bet";g.turn=g.lead;g.bet=0;g.checks=0;g.bettor=0
end
function R.sabacc_hand(g)
    g.hand_number=g.hand_number+1;g.round=1;g.lead=(g.hand_number+g.first)%2+1
    g.hands={{},{}};g.locked={0,0};g.deck={};g.discards={};g.field_used=false;g.played=0;g.caller=nil;g.final_left=0;g.reveal=false
    g.reason="";g.winner=0;g.dice={0,0};g.shifted=false;g.ready={false,false}
    for i=1,76 do g.deck[i]=i end;C.shuffle(g.deck,g.rng)
    local empty=g.sabacc_pot==0
    for seat=1,2 do pay(g,seat,1,"pot");if empty then pay(g,seat,1,"sabacc_pot") end;g.hands[seat]={s_draw(g),s_draw(g)} end
    s_betting(g)
end
function R.sabacc(rng)
    local g={game="sabacc",rng=rng,chips={100,100},pot=0,sabacc_pot=0,wins={0,0},hand_number=0,first=rng(2),match_winner=0}
    R.sabacc_hand(g);return g
end
local function s_after_action(g,seat)
    if g.caller and seat~=g.caller then g.final_left=g.final_left-1 end
    g.played=g.played+1
    if g.caller and g.final_left==0 then R.shift(g);s_finish(g,R.compare(g.hands[1],g.hands[2]),"call");return end
    if g.played>=2 and not g.caller then
        R.shift(g)
        if g.round>=6 then s_finish(g,R.compare(g.hands[1],g.hands[2]),"final");return end
        g.round=g.round+1;g.played=0;s_betting(g)
    else g.turn=3-seat end
    g.field_used=false
end
function R.s_action(g,seat,action,arg)
    if (g.phase~="bet" and g.phase~="play") or seat~=g.turn then return false,"not_your_turn" end
    if action=="fold" then s_finish(g,3-seat,"fold",true);return true end
    if g.phase=="bet" then
        if action=="check" and g.bet==0 then g.checks=g.checks+1
        elseif action=="bet" and g.bet==0 and g.chips[seat]>=2 then pay(g,seat,2,"pot");g.bet=2;g.bettor=seat
        elseif action=="call_bet" and g.bet==2 and g.bettor~=seat and g.chips[seat]>=2 then pay(g,seat,2,"pot");g.checks=2
        else return false,"bad_bet" end
        if g.checks==2 then g.phase="play";g.turn=g.lead;g.field_used=false else g.turn=3-seat end
        return true
    end
    local hand=g.hands[seat]
    if action=="lock" then
        local index=C.uint(arg,9)
        if g.field_used or not index or index>#hand then return false,"bad_field" end
        g.locked[seat]=index;g.field_used=true;return true
    elseif action=="draw" and #hand<9 then hand[#hand+1]=s_draw(g)
    elseif action=="trade" then
        local index=C.uint(arg,9)
        if not index or index<1 or index>#hand or index==g.locked[seat] then return false,"bad_card" end
        local old=hand[index];hand[index]=s_draw(g);g.discards[#g.discards+1]=old
    elseif action=="call_hand" and g.round>=4 and not g.caller then g.caller=seat;g.final_left=1
    elseif action~="hold" then return false,"bad_action" end
    s_after_action(g,seat);return true
end
function R.action(g,seat,action,arg)
    if g.phase=="finished" then return false,"finished" end
    if action=="next" and g.phase=="between" then
        if g.ready[seat] then return false,"already_ready" end
        g.ready[seat]=true
        if g.ready[1] and g.ready[2] then if g.game=="pazaak" then R.pazaak_set(g) else R.sabacc_hand(g) end end
        return true
    end
    if g.game=="pazaak" then return R.p_action(g,seat,action,arg) end
    return R.s_action(g,seat,action,arg)
end
function R.forfeit(g,seat,reason)
    g.phase="finished";g.turn=0;g.match_winner=3-seat;g.winner=3-seat;g.reason=reason;g.reveal=false
    if g.game=="sabacc" then award(g,"pot",3-seat);award(g,"sabacc_pot",3-seat) end
end
return R
