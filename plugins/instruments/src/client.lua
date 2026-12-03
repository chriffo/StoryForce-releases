local groups = {}
local s = {
    tab="play", volume=80, muted=false, learned={}, knows={}, visuals={}, candidates={},
    accessRev=1, groupRev=1, candidateRev=1, scoreRev=1, groupSession=0, catalogIndex=1, notice="", partMask=0,
    queue={}, cued={}, setRev=1,
}
local up, settings, playingTimer = false, false, false
local ownId, upload, preferred, previewing, lastOwn
-- Setlists. A solo queue (s.queue) plays on this client after the loaded song; a group's songs
-- (s.cued, by token) wait here until the server asks for them. Read scores stay in memory, so at
-- most cueMax of them and cueBytes of score text between the two.
local cueMax, cueBytes, nextCue = 8, 1572864, 0
local drums = 1 << 9
local pendingPick, pendingLearn, propEditor, emoteEditor, visualAck, visualSent, posing
local loading
local preferencesWritable, preferencesPending = true, false
local supportsRegions, audible
local unsavedNotice = "Preferences apply for this session only."

local function now() return math.floor((sf.now() or 0)*1000) end
local function audio_clock()
    if supportsRegions then return sf.voice_clock() end
end

local function preferences()
    if settings then return end
    settings = true
    supportsRegions = sf.voice_status().regions
    local stored, why = sf.data.get("profile","settings")
    if stored==nil then
        preferencesWritable = why=="none" or why=="corrupt"
    elseif type(stored)=="table" then
        preferencesWritable = stored.format==1
        if preferencesWritable then
            local volume = stored.volume
            if type(volume)=="number" and volume>=0 and volume<=100 and volume==math.floor(volume)
                and type(stored.muted)=="boolean" then
                volume=math.floor(volume)
                s.volume, s.muted = volume, stored.muted
            end
            if C.instruments[stored.instrument] then preferred=stored.instrument end
            if type(stored.loop)=="boolean" then s.loop=stored.loop end
        end
    elseif type(stored)=="string" then
        -- The host imports both the original volume/mute pair and the newer instrument field.
        local fields = sf.split(stored," ",4)
        local volume = C.uint(fields[1],100)
        if (#fields==2 or #fields==3) and volume and (fields[2]=="0" or fields[2]=="1") then
            s.volume, s.muted = volume, fields[2]=="1"
            if C.instruments[fields[3]] then preferred=fields[3] end
        end
    end
end

local function draw()
    if not up then return end
    local status = sf.voice_status()
    local available = supportsRegions==true and status.state=="ready"
    audible = available
    s.audioError = nil
    if not supportsRegions then s.audioError="Update the StoryForce client module to hear instruments."
    elseif not available then
        s.audioError = status.why=="engine" and "Update the StoryForce game to hear instruments (its sound channel is missing)."
            or status.why=="openal" and "Instruments need the software mixer. Type s_UseOpenAL 0, then snd_restart."
            or status.why=="device" and "No active sound device, so instruments are silent."
            or "Audio unavailable. Use the software mixer and an active sound device."
    end
    s.nearby = {}
    for i=1,2 do
        local performance=groups[i]
        if performance and not performance.quiet then s.nearby[#s.nearby+1]=performance.name end
    end
    s.busy = upload~=nil or ownId~=nil
    s.picking = pendingPick~=nil or s.read~=nil
    s.loading = loading()
    s.setRows = s.group and (s.gset and s.gset.rows or {}) or s.queue
    s.setAt = nil
    for i, entry in ipairs(s.setRows) do if entry.key==s.setKey then s.setAt=i end end
    s.setCount = #s.queue
    for _ in pairs(s.cued) do s.setCount=s.setCount+1 end
    if s.group then s.repeating = s.gset ~= nil and s.gset.loop else s.repeating = s.loop==true end
    s.target = nil
    local self = s.group and s.group.members[s.group.selfIndex]
    if self then
        s.target = self
        if self.alias==s.group.leader then
            for _, entry in ipairs(s.group.members) do if entry.alias==s.partTarget then s.target=entry end end
        end
    end
    s.learnPending = pendingLearn
    s.canPreview = not s.busy and available and not s.muted and s.volume>0
    s.sending = upload and upload.stage=="sending" and
        ("Sending score  "..(upload.next-1).."/"..#upload.score.chunks) or nil
    up = menu.draw(s)
end
local function gain(p)
    local level=s.muted and 0 or p.gain*s.volume//100
    sf.voice_gain(p.group,level)
    if p.level and p.level>0 and level==0 then sf.voice_stop(p.group) end
    if p.level==0 and level>0 then p.resume=true end
    p.level=level
end
local function stop_preview()
    if previewing then sf.voice_stop(3); previewing=false end
end
local function store_preferences()
    if preferencesWritable then
        local ok,why=sf.data.put("profile","settings",{format=1,volume=s.volume,muted=s.muted,instrument=preferred or "midi",loop=s.loop==true})
        if ok then
            if s.notice==unsavedNotice then s.notice="" end
            return
        end
        if why=="rate" then
            preferencesPending=sf.timer("prefs",250)
            if preferencesPending then return end
        end
    end
    s.notice=unsavedNotice
end
local function save()
    if not preferencesPending then store_preferences() end
    if previewing then sf.voice_gain(3,s.muted and 0 or s.volume) end
    for i=1,2 do if groups[i] then gain(groups[i]) end end
end
local function drop(p)
    sf.voice_stop(p.group)
    groups[p.group]=nil
end
local function find(id)
    for i=1,2 do if groups[i] and groups[i].id==id then return groups[i] end end
end
local function arm_play()
    for i=1,2 do
        if groups[i] and groups[i].base and not playingTimer then playingTimer=sf.timer("play",100) end
    end
end
local function clean_name(name,limit)
    return name and name~="" and #name<=limit and sf.clean(name,limit)==name
end
local function begin(msg)
    local f=sf.split(msg," ",5)
    local id,ms=C.uint(f[2],99),C.uint(f[3],C.SONG_MS_MAX)
    if #f~=5 or not id or id<1 or not ms or ms<1 or not clean_name(f[5],48) then return end
    local instrument=f[4]
    local routes
    if instrument:sub(1,1)=="@" then
        routes=C.note_routes(instrument)
        if not routes then return end
    elseif not C.instruments[instrument] then return end
    local old=find(id)
    if old then drop(old) end
    local group=not groups[1] and 1 or not groups[2] and 2
    if not group then
        local oldest=groups[1].seen<=groups[2].seen and groups[1] or groups[2]
        if now()-oldest.seen<=8000 then return id end
        group=oldest.group; drop(oldest)
    end
    preferences()
    groups[group]={id=id,ms=ms,instrument=instrument,routes=routes,name=f[5],group=group,
        notes={},cursor=1,gain=0,last=0,total=0,seen=now(),offsets={},offsetSlot=0}
    sf.voice_gain(group,0)
    arm_play()
    return id
end
local function receive(msg)
    local parts=sf.split(msg,"\n",2)
    local id=C.uint(parts[1]:sub(3),99)
    local p=find(id)
    if not p then return end
    local rows={}
    local index,t,last,_,count,ending=C.check(parts[2],rows)
    if not index or (p.expected and p.expected~=index) or t<p.last or ending>p.ms or p.total+count>C.SONG_NOTES_MAX then
        drop(p); s.notice="A performance sent an invalid score."; draw(); return
    end
    p.expected=index+1; p.last=last; p.seen=now(); p.total=p.total+count
    local programs={}
    for _,r in ipairs(rows) do
        if r[4] then
            if not p.routes or p.routes[r[2]+1] then
                -- time:20, program:7, channel:4, key:7, velocity:7, duration:15
                p.notes[#p.notes+1]=(((((r[1]*128+(programs[r[2]] or 0))*16+r[2])*128+r[3])*128+r[4])*32768+r[5])
            end
        else programs[r[2]]=r[3] end
    end
end
-- "O <id> <routes>": a member dropped out of the group's song, so their parts go quiet. What is
-- already sounding stops and the score picks up again at the current moment.
local silent="@"..string.rep("-,",15).."-"
local function reroute(msg)
    local f=sf.split(msg," ",4)
    local p=find(C.uint(f[2],99))
    if #f~=3 or not p or not p.routes then return end
    local routes=C.note_routes(f[3]) or (f[3]==silent and {})
    if not routes then return end
    p.routes,p.kitRoutes=routes,nil
    if p.base then sf.voice_stop(p.group); p.resume=true end
end
local function first_note(p,t)
    local a,b=1,#p.notes+1
    while a<b do
        local mid=(a+b)//2
        if p.notes[mid]>>40<t then a=mid+1 else b=mid end
    end
    return a
end
-- Delivery delay only makes a position look late, so the earliest-looking of the last eight
-- updates is the best estimate of the clock offset. A single delayed update moves nothing.
local function settle(p,offset)
    p.offsetSlot=p.offsetSlot%8+1
    p.offsets[p.offsetSlot]=offset
    local best=offset
    for i=1,8 do
        local value=p.offsets[i]
        if value and value<best then best=value end
    end
    return best
end
local function align(p,clock,pos)
    p.base=clock-pos
    local first=first_note(p,pos)
    -- Resume held notes near a seek without rescanning a dense score from its beginning.
    p.cursor=math.max(1,first-64)
    p.layer=1
    p.seek=pos
end
-- Milliseconds until the next strike on the same channel that damps this one (the same region
-- or exclusive class), looking at most 'most' buffered notes ahead. Also returns the notes examined.
local function damping(p,cursor,packed,sounding,region,most)
    local onset,channel=packed>>40,(packed>>29)&15
    local limit=onset+(region.last-region.first)//48
    local last=math.min(#p.notes,cursor+most)
    for i=cursor+1,last do
        local other=p.notes[i]
        local at=other>>40
        if at>=limit then return nil,i-cursor end
        if at>onset and (other>>29)&15==channel then
            local later=voices.strike((other>>33)&127,channel,(other>>22)&127,sounding,(other>>15)&127)
            if later and voices.damps(later,region) then return at-onset,i-cursor end
        end
    end
    return nil,last-cursor
end
local play
local function position(msg)
    local f=sf.split(msg," ",5)
    local p=find(C.uint(f[2],99))
    if not p then return end
    local pos,level=C.uint(f[3],p.ms),C.uint(f[4],100)
    if #f~=4 or not pos or not level then return end
    local clock=audio_clock()
    local refresh=p.quiet or (clock~=nil)~=audible
    p.seen=now(); p.gain=level; p.quiet=false
    gain(p)
    if clock then
        local held=p.pos==pos and pos>0
        if held and not p.held then sf.voice_stop(p.group) end
        if not p.base or p.held or held then p.offsets,p.offsetSlot={},0 end
        if not held then
            local best=settle(p,clock-pos)
            if not p.base or p.held or math.abs(best-p.base)>300 then
                if p.base then sf.voice_stop(p.group) end
                align(p,clock,clock-best)
                p.held=false
                play(p,clock,2)
            end
        end
        p.held=held
    else p.base=nil end
    p.pos=pos
    if refresh then draw() end
    arm_play()
end
play=function(p,clock,calls)
    -- The first position message certifies two seconds of onsets, including silence.
    if p.base and not p.firstCoverage then p.firstCoverage=math.min(p.ms,clock-p.base+2000) end
    if not p.base or p.held or not p.level or p.level==0 then return end
    local t=clock-p.base
    if p.resume then align(p,clock,t); p.resume=false; p.ringing=nil end
    if p.ringBase~=p.base or not p.ringing then p.ringBase,p.ringing=p.base,{} end
    local cursor,layer=p.cursor,p.layer
    if not p.seek and cursor<=#p.notes and (p.notes[cursor]>>40)<t-100 then
        cursor,layer=first_note(p,t-100),1
    end
    if cursor>#p.notes or p.notes[cursor]>>40>t+300 then
        p.cursor,p.layer,p.seek=cursor,layer,nil
        return
    end

    -- Describe the nearby score once per scheduling pass. Bound work even for a file
    -- with thousands of simultaneous notes. Reading ahead never advances the play cursor.
    -- Two simultaneous performances share the same Lua event budget.
    local maxWalk=calls*64
    local from,to=math.max(1,cursor-48),math.min(#p.notes,cursor+maxWalk+48)
    local groupAtNote,lastGroup={},{}
    local previousHit,previousStroke,previousOpen={},{},{}
    local lastHit,lastStroke,lastOpen={},{},{}
    local kitHits={kit={},rock={}}
    local lastKitHit={kit={},rock={}}
    local cymbals={[49]=true,[51]=true,[52]=true,[53]=true,[55]=true,[57]=true,[59]=true}
    local phrased={fanfar=true,flute=true,sax=true,strings=true}
    -- Several channels may feed one kit, or one ensemble channel may feed both kits.
    -- Ask the voice mapper once per route/program; a pitched note never chokes a cymbal.
    p.kitRoutes=p.kitRoutes or {}
    local function kit_mask(ch,program)
        local id=ch*128+program
        if p.kitRoutes[id] then return p.kitRoutes[id] end
        local part=p.routes and p.routes[ch+1]
        local mask=0
        if p.routes and not part then p.kitRoutes[id]=0; return 0 end   -- a channel nobody plays now
        for k=1,part and #part or 1 do
            local ride=voices.strike(program,ch,51,part and part[k] or p.instrument,96)
            if ride and ride.key==51 then mask=mask|(ride.sound=="rock" and 2 or 1) end
        end
        p.kitRoutes[id]=mask
        return mask
    end
    local function mark_hit(bank,i,at,key)
        local piece=(key==44 or key==46) and 42 or key
        local hit=lastKitHit[bank][piece]
        if not hit or hit.at~=at then
            local nextHit={at=at}
            if hit then hit.following=nextHit end
            hit=nextHit
            lastKitHit[bank][piece]=hit
        end
        if key==42 or key==44 then hit.closed=true end
        kitHits[bank][i]=hit
    end
    for i=from,to do
        local note=p.notes[i]
        local at,ch,key=note>>40,(note>>29)&15,(note>>22)&127
        if at>t+2500 then to=i-1; break end
        local group=lastGroup[ch]
        if not group or at~=group.at then
            local prior=group
            group={at=at,lo=key,hi=key,keys=1,finish=at+(note&32767),previous=prior,
                program=(note>>33)&127}
            if prior then prior.following=group end
            lastGroup[ch]=group
        elseif key~=group.lo and key~=group.hi then
            group.keys=math.min(3,group.keys+1)
            group.lo,group.hi=math.min(group.lo,key),math.max(group.hi,key)
        end
        groupAtNote[i]=group
        local id=ch*128+key
        previousHit[i],lastHit[id]=lastHit[id],i
        previousStroke[i],lastStroke[ch]=lastStroke[ch],i
        if key~=62 and key~=64 then previousOpen[i],lastOpen[ch]=lastOpen[ch],i end
        if cymbals[key] or key==42 or key==44 or key==46 then
            local kits=kit_mask(ch,(note>>33)&127)
            if kits&1~=0 then mark_hit("kit",i,at,key) end
            if kits&2~=0 then mark_hit("rock",i,at,key) end
        end
    end
    local function connected(left,right,sounding)
        if not left or not right or left.keys~=1 or right.keys~=1 then return false end
        return math.abs(right.at-left.finish)<=18 and
            (sounding~="midi" or C.natural(left.program)==C.natural(right.program))
    end

    -- The mixer accepts whole voices. Reserve space for the next stroke even at
    -- the edge of a network chunk, where the following cymbal hit may still be unknown.
    local frontier=p.notes[to+1] and p.notes[to+1]>>40 or math.max(p.last,p.firstCoverage)
    local pendingRings={}
    local function cymbal_tail(v,i,region,hit)
        local at=p.notes[i]>>40
        local id=(v.sound=="rock" and 128 or 0)+region.key
        local priorEnd=pendingRings[id] or p.ringing[id] or 0
        local successor=hit.following
        local nextAt=successor and successor.at or frontier
        local ending=at+(region.last-region.first)//48
        if successor then
            local third=successor.following
            ending=math.min(ending,nextAt+180,third and third.at or frontier)
        end
        if priorEnd>nextAt then ending=math.min(ending,nextAt) end
        if ending-at<10 then return false end
        local hold=ending-at
        if successor then hold=math.min(hold,math.max(10,nextAt-at))
        elseif hold<v.ms then hold=math.max(10,hold-15) end
        v.ms,v.release=hold,ending-at-hold
        pendingRings[id]=math.max(priorEnd,ending)
        return true
    end

    local function shape(v,i,packed,sounding,region,start)
        local onset,key,velocity=packed>>40,(packed>>22)&127,(packed>>15)&127
        local group=groupAtNote[i]
        if region then
            -- Hand and marching drums can map several written pitches to one drum.
            local prior=previousHit[i]
            if sounding=="ferrix" then prior=previousStroke[i]
            elseif sounding=="gungan" and region.key==63 then prior=previousOpen[i] end
            if prior then
                local other=p.notes[prior]
                local gap=onset-(other>>40)
                if gap>0 and gap<=350 and (other>>15)&127==velocity then
                    -- Mix high and low time bits so evenly spaced strokes still vary.
                    local seed=onset*1103515245+region.key*12345
                    local percent=96+((seed~(seed>>16))%9)
                    v.gain=math.max(1,(v.gain*percent+50)//100)
                end
            end
            local hit=kitHits[v.sound][i]
            if hit and cymbals[region.key] then
                if not cymbal_tail(v,i,region,hit) then return false end
            elseif hit and region.key==46 then
                local closed=hit.closed and hit or hit.following
                if closed and closed.closed then
                    local gap=closed.at-onset
                    if gap<v.ms+v.release then v.ms,v.release=math.max(10,gap),5 end
                end
            end
        elseif phrased[v.sound] then
            if connected(group.previous,group,sounding) then v.attack=math.min(20,math.max(1,v.ms//3)) end
            if connected(group,group.following,sounding) then v.release=math.min(v.release,22)
            elseif v.ms<=180 and (not group.following or group.following.at>group.finish+18) then
                v.release=math.min(v.release,math.max(8,v.ms//3))
            end
        end

        local delay=0
        if v.sound=="pluck" and group.keys>=3 then
            -- Keep both the bass string and the written note-offs on the score clock.
            -- A chord cut by the analysis window has no reliable pitch range.
            if (from==1 or p.notes[from-1]>>40~=onset) and
               (to==#p.notes or p.notes[to+1]>>40~=onset) then
                delay=math.min(16*(key-group.lo)//(group.hi-group.lo),math.max(0,(packed&32767)-10))
            end
        end
        if onset+delay>=start then
            local wait=onset+delay-start
            v.at,v.ms=v.at+wait,math.max(10,v.ms-wait)
        else
            -- Start partway into the recording. Once inside a sustain loop, enter at
            -- its seam so every future wrap still reaches the original repeat point.
            local elapsed=start-onset-delay
            local frame=v.first_frame+math.floor(elapsed*48*2^(v.cents/1200))
            if v.loop then frame=math.min(frame,v.loop_frame) end
            if frame+3>=v.end_frame then return false end
            v.first_frame,v.attack=frame,math.min(12,v.ms)
        end
        return true
    end

    local batch,first,firstLayer={},cursor,layer
    local checkpoint=p.unison
    local function submit()
        local accepted,why=sf.voices(p.group,batch)
        if accepted==false and why=="rate" then
            p.cursor,p.layer,p.unison=first,firstLayer,checkpoint
            return false
        end
        for id,ending in pairs(pendingRings) do p.ringing[id]=ending end
        pendingRings={}
        checkpoint=p.unison
        return true
    end
    local function duplicate(v,packed,channel)
        local at=packed>>40
        if (cursor==1 or p.notes[cursor-1]>>40~=at) and
           (cursor==#p.notes or p.notes[cursor+1]>>40~=at) then return false end
        if not p.unison or p.unison.at~=at then p.unison={at=at} end
        local seen=p.unison[v.sound]
        if not seen then seen={}; p.unison[v.sound]=seen end
        -- The low 29 bits contain the written pitch, velocity and full duration.
        -- Compare across channels only, retaining distinct instruments and articulations.
        local signature=(v.first_frame<<29)|(packed&0x1fffffff)
        local original=seen[signature]
        if original then return original~=channel end
        seen[signature]=channel
        return false
    end
    local walked,scan=0,calls*120
    while cursor<=#p.notes and walked<maxWalk do
        local packed=p.notes[cursor]
        local onset=packed>>40
        if onset>t+300 then break end
        local dur=packed&32767
        local start=onset
        if p.seek and onset<p.seek then
            start=math.max(t,p.seek)
            dur=dur-(start-onset)
        end
        local channel=(packed>>29)&15
        local part=p.routes and p.routes[channel+1]
        if p.routes and not part then
            -- nobody plays this channel any more
            cursor,layer=cursor+1,1
        elseif dur>0 and start>=t-100 then
            if #batch==0 then first,firstLayer=cursor,layer end
            local key,program=(packed>>22)&127,(packed>>33)&127
            local sounding=part and part[layer] or p.instrument
            local region=voices.strike(program,channel,key,sounding,(packed>>15)&127)
            -- A strike that began before a seek is over; only held pitched notes resume.
            if not region or start==onset then
                local damp,used
                if region and scan>0 then
                    damp,used=damping(p,cursor,packed,sounding,region,math.min(24,scan))
                    scan=scan-used
                end
                local v=voices.voice(program,channel,key,(packed>>15)&127,dur,
                    math.max(0,p.base+start),sounding,damp)
                if not duplicate(v,packed,channel) and shape(v,cursor,packed,sounding,region,start) then
                    batch[#batch+1]=v
                end
            end
            if part and layer<#part then layer=layer+1
            else cursor,layer=cursor+1,1 end
        else cursor,layer=cursor+1,1 end
        walked=walked+1
        if #batch==32 then
            if not submit() then return end
            batch={}; calls=calls-1
            if calls==0 then break end
        end
    end
    if #batch>0 and not submit() then return end
    if cursor>#p.notes or (p.notes[cursor]>>40)>=(p.seek or 0) then p.seek=nil end
    p.cursor,p.layer=cursor,layer
end

local refusals = {
    invalid="Invalid score or request.",
    too_big="Choose a MIDI file of 512 KiB or less.",
    too_long="This score is too long.",
    too_many="This score has too many notes or changes.",
    empty="This score contains no notes.",
    busy="A performance slot is busy. Try again in a moment.",
    denied="Only directors can perform here.",
    skill="Buy the Instruments skill to perform.",
    instrument="This character needs to learn that instrument first.",
    slots="All available instrument slots are filled.",
    login="Choose an active character to learn instruments and perform.",
    unavailable="The server could not save that change. Try again.",
    group="The group cannot make that change right now.",
    near="Move closer to the other musician.",
    invite="That invitation is no longer available.",
    part="Choose an available MIDI part.",
    score="Choose and share a MIDI score first.",
    appearance="The server refused that emote or attachment.",
    rate="The server cannot accept this upload right now.",
    unreadable="The file could not be read.",
    setlist_full="The setlist is full.",
    setlist="That song is no longer in the setlist.",
    leader="Only the group leader can reorder the setlist.",
    stop="Only the group leader can stop the group or clear its song.",
    loop="Only the group leader can set the group to repeat.",
}

local function revise(value) return value%999999+1 end

local function send(message)
    if sf.send(message) then return true end
    s.notice="The server could not receive the request. Try again."
    return false
end

local function selected_catalog()
    return C.catalog[s.catalogIndex+1][1]
end

local function valid_instrument(item)
    return item~="midi" and C.instruments[item]~=nil
end

local function row_index(detail, key, revision, size)
    local fields=sf.split(detail," ",4)
    if #fields~=3 or fields[1]~=key or C.uint(fields[3],999999)~=revision then return end
    local index=C.uint(fields[2],size)
    if index and index>0 then return index end
end

local function load_visuals()
    local item=selected_catalog()
    if s.knows[item] and not s.visuals[item] then send("Y "..item) end
end

local function read_access(msg)
    local fields=sf.split(msg," ",8)
    local rank=C.uint(fields[2],3)
    if not rank then return end
    local slots=rank==0 and 0 or 2*rank-1
    if #fields-2>slots then return end
    local learned, knows={}, {}
    for i=3,#fields do
        local item=fields[i]
        if not valid_instrument(item) or knows[item] then return end
        learned[#learned+1],knows[item]=item,true
    end
    if pendingLearn and knows[pendingLearn] then
        s.notice="Learned "..menu.instrument(pendingLearn).."."
    end
    pendingLearn, s.confirmLearn = nil, nil
    if s.accessMessage~=msg then
        s.accessRev=revise(s.accessRev)
        s.groupRev=revise(s.groupRev)
        s.visuals={}
        emoteEditor, propEditor=nil,nil
        s.accessMessage=msg
    end
    if not knows[s.instrument] then stop_preview() end
    s.rank,s.slots,s.learned,s.knows=rank,slots,learned,knows
    s.instrument=knows[preferred] and preferred or learned[1]
    if s.tab=="manage" then load_visuals() end
end

local function emote_name(name)
    if not name or #name==0 or #name>48 then return false end
    for i=1,#name do
        local char=name:byte(i)
        local letter=(char>=65 and char<=90) or (char>=97 and char<=122)
        if not letter and (i==1 or (char~=95 and (char<48 or char>57))) then return false end
    end
    return true
end

local function read_visuals(msg)
    local lines=sf.split(msg,"\n",3)
    local f=sf.split(lines[1]," ",4)
    if #lines>2 or #f~=3 or not s.knows[f[2]] or (f[3]~="-" and not emote_name(f[3])) then return end
    local appearance={}
    if f[3]~="-" then appearance.emote=f[3] end
    if lines[2]=="-" then
        appearance.bare=true
    elseif lines[2] then
        local prop=sf.split(lines[2],"|",3)
        if #prop~=2 or not clean_name(prop[1],63) or prop[1]:sub(-1)=="/" or #prop[2]==0 or #prop[2]>95 then return end
        appearance.model, appearance.placement=prop[1],prop[2]
    end
    s.visuals[f[2]]=appearance
end

local function read_group(msg)
    if msg=="W 0" then return false end
    local lines=sf.split(msg,"\n",18)
    local info=sf.split(lines[1]," ",9)
    if #info~=9 or (#lines-1)>16 then return nil end
    local leader,selfIndex=C.uint(info[2],9999999),C.uint(info[3],#lines-1)
    local phase, perf=info[4],C.uint(info[5],99)
    local ms,mask=C.uint(info[6],C.SONG_MS_MAX),C.uint(info[7],65535)
    local parts=C.parts(info[8])
    if not leader or leader==0 or not selfIndex or selfIndex==0 or not perf or not ms or not mask or not parts
        or (phase~="I" and phase~="L" and phase~="R" and phase~="P") or not clean_name(info[9],48) then return nil end
    local members, aliases={}, {}
    for i=2,#lines do
        -- "<alias> <rank> <instrument> <parts> <out> <name>"; out 1: sitting out the set
        local row=sf.split(lines[i]," ",6)
        local alias,rank=C.uint(row[1],9999999),C.uint(row[2],3)
        local parts=row[4]=="0" and 0 or C.channels(row[4])
        if #row~=6 or not alias or alias==0 or aliases[alias] or not rank or rank==0 or not parts
            or (row[5]~="0" and row[5]~="1") or not valid_instrument(row[3]) or not clean_name(row[6],48) then return nil end
        aliases[alias]=true
        members[#members+1]={alias=alias,rank=rank,instrument=row[3],parts=parts,out=row[5]=="1",name=row[6]}
    end
    if not aliases[leader] then return nil end
    return {leader=leader,selfIndex=selfIndex,phase=phase,perf=perf,ms=ms,mask=mask,parts=parts,filename=info[9],members=members}
end

local function read_candidates(msg)
    local lines=sf.split(msg,"\n",66)
    local candidates={}
    for i=2,#lines do
        local row=sf.split(lines[i]," ",3)
        local alias,rank=C.uint(row[1],9999999),C.uint(row[2],3)
        if #row~=3 or not alias or alias==0 or not rank or rank==0 or not clean_name(row[3],48) then return end
        candidates[#candidates+1]={alias=alias,rank=rank,name=row[3]}
    end
    s.candidates=candidates
    s.candidateRev=revise(s.candidateRev)
end

local function member()
    return s.group and s.group.members[s.group.selfIndex]
end

local function group_idle()
    return s.group and (s.group.phase=="I" or s.group.phase=="R")
end

-- PICK SONG in a group: with no song, or replacing a loaded one that is not counting down.
local function group_pickable()
    local g=s.group
    return g and (g.phase=="I" or (g.phase=="R" and not (s.gset and s.gset.autoAt)))
end
menu.pickable=group_pickable

local function search()
    local self=member()
    if self and self.alias==s.group.leader and group_idle() then send("X") end
end

local function ack_visuals(id)
    if not id or id==0 or id==visualSent then return end
    visualAck=id
    if sf.send("Z "..id) then
        visualAck,visualSent=nil,id
    else
        sf.timer("visual",200)
    end
end

local function clear_visual_ack(id)
    if id==visualAck or not id then visualAck=nil end
    if id==visualSent or not id then visualSent=nil end
end

local function cancel_read()
    if not s.read then return end
    s.read=nil
    midi.close()
    sf.file_close()
    sf.timer_cancel("read")
end

-- While the group's set counts down to its next song, redraw each second and, when it is due, ask
-- the server to start it ("U A"). Every member's client asks, a quarter second apart by roster
-- order; the first starts the song and the server ignores the rest.
local function arm_autostart()
    local g, set = s.group, s.gset
    if g and set and set.running and set.autoAt and g.phase=="R" then
        local due = set.autoAt + (g.selfIndex-1)*250 - now()
        sf.timer("autostart", math.max(100, math.min(1000, due)))
    else
        sf.timer_cancel("autostart")
    end
end

local function autostart_tick()
    local g, set = s.group, s.gset
    if not (g and set and set.running and set.autoAt and g.phase=="R") then return end
    local clock = now()
    if clock >= set.autoAt + (g.selfIndex-1)*250 and clock >= (set.fired or 0) + 3000 and sf.send("U A") then
        set.fired = clock
    end
    arm_autostart()
end

-- "L <running> <wait> <repeat> <next>" then "<key> <owner> <token> <ms> <title>" per queued song.
local function read_set(msg)
    local lines=sf.split(msg,"\n",14)
    local head=sf.split(lines[1]," ",5)
    local wait=C.uint(head[3],C.SONG_MS_MAX)
    if #head~=5 or (head[2]~="0" and head[2]~="1") or not wait or #lines>13 or (head[4]~="0" and head[4]~="1")
        or (head[5]~="-" and not clean_name(head[5],48)) then return end
    local rows={}
    for i=2,#lines do
        local f=sf.split(lines[i]," ",5)
        local key,alias,token,ms=C.uint(f[1],9999),C.uint(f[2],999),C.uint(f[3],999),C.uint(f[4],C.SONG_MS_MAX)
        if #f~=5 or not key or not alias or not token or not ms or not clean_name(f[5],48) then return end
        rows[#rows+1]={key=key,alias=alias,token=token,ms=ms,title=f[5]}
    end
    local old=s.gset
    s.gset={running=head[2]=="1",autoAt=wait>0 and now()+wait or nil,loop=head[4]=="1",staged=head[5]~="-" and head[5] or nil,rows=rows}
    if old and old.autoAt and s.gset.autoAt then s.gset.fired=old.fired end
    s.setRev=revise(s.setRev)
    -- A song of ours the server no longer lists was removed: let its score go. One not listed yet
    -- may simply not have reached the server.
    local self=member()
    local mine={}
    for _,entry in ipairs(rows) do
        if self and entry.alias==self.alias then mine[entry.token]=true end
    end
    for token,cue in pairs(s.cued) do
        if mine[token] then cue.seen=true elseif cue.seen then s.cued[token]=nil end
    end
    arm_autostart()
end

local function update_group(msg)
    local new=read_group(msg)
    if new==nil then return end
    local old=s.group
    if not old and not new then return end
    -- Our parts changed without our asking, on the same score: the leader dealt them.
    if old and new and not s.partPending and old.filename==new.filename and old.ms==new.ms then
        local before,after=old.members[old.selfIndex],new.members[new.selfIndex]
        if before.alias==after.alias and before.parts~=after.parts then
            local leader
            for _,entry in ipairs(new.members) do if entry.alias==new.leader then leader=entry.name end end
            s.notice=(leader or "The leader").." set your parts: "..
                (after.parts==0 and "Automatic" or C.channels_text(after.parts))
        end
    end
    s.partPending=false
    if old and new then
        local before,after=old.members[old.selfIndex],new.members[new.selfIndex]
        if before.alias==after.alias and before.out~=after.out then
            s.notice=after.out and "You dropped out. REJOIN plays from the next song." or
                new.phase=="P" and "You rejoin from the next song." or ""
        end
    end
    if not old or not new then
        -- joined or left a group: its setlist and our songs queued in it go
        s.gset,s.cued,s.cueRetry,s.partTarget,s.setKey=nil,{},nil,nil,nil
        s.setRev=revise(s.setRev)
        sf.timer_cancel("autostart")
    end
    if not old or not new or old.leader~=new.leader or old.members[old.selfIndex].alias~=new.members[new.selfIndex].alias then
        s.groupSession=s.groupSession+1
        s.candidates={}
        s.candidateRev=revise(s.candidateRev)
        if s.read and s.read.scope=="group" then cancel_read() end
        -- a new leader keeps our upload on the server (E <id> ends it if not); only leaving drops it
        if upload and upload.scope=="group" and (not old or not new) then upload=nil end
        clear_visual_ack()
    end
    s.group=new or nil
    if s.groupMessage~=msg then s.groupRev=revise(s.groupRev) end
    s.groupMessage=msg
    if not old and new then
        s.invite=nil
    end
    if new and (not old or #old.members~=#new.members) and s.tab=="group" then search() end
    if new and new.phase=="P" then
        ack_visuals(new.perf)
        if not old or old.phase~="P" then s.notice="" end
    elseif old and old.phase=="P" then
        clear_visual_ack(old.perf)
        s.notice="Performance ended."
    elseif old and new and old.phase~=new.phase then
        if new.phase=="R" then s.notice=""
        elseif new.phase=="I" and s.notice=="Stop requested." then s.notice="Score cleared." end
    end
    arm_autostart()
end

local function read_invite(msg)
    local f=sf.split(msg," ",3)
    local alias=C.uint(f[2],9999999)
    if alias==0 and #f==2 then s.invite=nil; return end
    if not alias or alias==0 or not clean_name(f[3],48) then return end
    if not s.invite or s.invite.alias~=alias or s.invite.name~=f[3] then
        sf.notice(f[3].." invited you to play. Open Instruments > Group to respond.")
    end
    s.invite={alias=alias,name=f[3]}
end

local function locked() return upload or ownId end
-- reading a song to perform or share (a song read into the setlist holds nothing up)
loading=function()
    return (pendingPick~=nil and pendingPick.scope~="cue") or (s.read~=nil and s.read.scope~="cue")
end

-- scope "solo" loads the song to perform, "group" shares it with the group now, and "cue" adds it
-- to the setlist (allowed while performing).
local function pick_song(scope)
    if (scope~="cue" and locked()) or s.read or pendingPick then return end
    pendingPick={scope=scope,session=s.groupSession,inGroup=s.group~=nil}
    if not sf.file_pick("mid midi") then
        pendingPick=nil
        s.notice="The file picker could not open."
    else
        s.notice=""
    end
end

local function valid_pick(pick)
    if not pick then return false end
    if pick.scope=="cue" then
        return pick.session==s.groupSession and (s.group~=nil)==pick.inGroup and #s.learned>0
    end
    if locked() then return false end
    if pick.scope=="group" then return group_pickable() and pick.session==s.groupSession end
    return not s.group and s.knows[s.instrument]
end

local function start_upload(score, scope)
    local self=member()
    local instrument=scope=="group" and self and self.instrument or s.instrument
    if not instrument or not s.knows[instrument] then return end
    -- A solo performer plays the whole score or the channels ticked in it.
    local part=""
    if scope=="solo" then
        if s.partMask==0 then return end
        if s.partMask~=score.mask then part=":"..C.channels_text(s.partMask) end
    end
    upload={stage="offering",score=score,scope=scope,instrument=instrument..part,deadline=now()+10000}
end

local function offer_upload()
    local score=upload.score
    if sf.send("H "..score.ms.." "..score.notes.." "..#score.chunks.." "..upload.instrument.." "..score.name) then
        upload.stage="waiting"
        s.notice="Waiting for the server."
    end
    sf.timer("upload",200)
end

local function send_stop()
    local scope = upload and upload.scope or (s.group and "group" or "solo")
    if sf.send("S") then
        upload=nil
        s.notice="Stop requested."
        if pendingPick then pendingPick=nil end
        cancel_read()
        return
    end
    if not upload or upload.stage~="stopping" then
        upload={stage="stopping",scope=scope,deadline=now()+10000}
    end
    sf.timer("upload",200)
end

local function upload_tick()
    if now()>=upload.deadline then
        local stage=upload.stage
        if stage=="waiting" or stage=="sending" then
            send_stop()
            s.notice=stage=="waiting" and "The server did not answer." or "The upload timed out."
        else
            upload=nil
            s.notice="The server did not answer."
        end
    elseif upload.stage=="offering" then offer_upload()
    elseif upload.stage=="waiting" then sf.timer("upload",200)
    elseif upload.stage=="stopping" then send_stop()
    else
        local chunks=upload.score.chunks
        if sf.send("C\n"..chunks[upload.next]) then
            upload.next=upload.next+1
            upload.deadline=now()+15000
        end
        if upload.next>#chunks then
            s.notice=upload.cue and "" or upload.scope=="group" and "Score sent. Waiting for the group score." or "Score sent."
            upload=nil
        else sf.timer("upload",200) end
    end
end

-- A song read for the setlist. In a group it goes to the server's list and waits here under its
-- token; solo it becomes the loaded song when there is none, otherwise it joins the queue.
local function add_cue(score)
    local count, bytes = 0, score.bytes
    for _, queued in ipairs(s.queue) do count, bytes = count+1, bytes+queued.bytes end
    for _, cue in pairs(s.cued) do count, bytes = count+1, bytes+cue.score.bytes end
    if count>=cueMax or bytes>cueBytes then s.notice=refusals.setlist_full; return end
    repeat nextCue=nextCue%999+1 until not s.cued[nextCue]
    score.key=nextCue
    if s.group then
        if send("A "..nextCue.." "..score.ms.." "..score.name) then s.cued[nextCue]={score=score} end
    elseif not s.score and not locked() then
        s.score,s.partMask=score,score.mask
        s.scoreRev=revise(s.scoreRev)
    else
        s.queue[#s.queue+1]=score
    end
    s.setRev=revise(s.setRev)
end

-- "U <token>": the server wants our queued group song now. Retried for ten seconds while this
-- client is still sending something else.
local function upload_cue(token)
    local cue=s.cued[token]
    if not cue or not s.group then s.cueRetry=nil; return end
    if locked() then
        if not s.cueRetry or s.cueRetry.token~=token then s.cueRetry={token=token,deadline=now()+10000} end
        if now()<s.cueRetry.deadline then sf.timer("set",500) else s.cueRetry=nil end
        return
    end
    s.cueRetry=nil
    s.cued[token]=nil
    start_upload(cue.score,"group")
    if upload then upload.cue=true; offer_upload() end
end

-- The solo set moves on: the first queued song becomes the loaded one and is performed. A player
-- who left the drums out of the last song leaves them out of this one too. With REPEAT the song
-- that ended goes to the back of the queue, or with nothing queued plays again as it was.
local function next_solo()
    local score=s.score
    if s.loop and score and #s.queue>0 then s.queue[#s.queue+1]=score end
    if #s.queue>0 then
        score=table.remove(s.queue,1)
        s.score,s.partMask=score,score.mask
        if s.dropDrums and score.mask & drums~=0 and score.mask~=drums then s.partMask=score.mask & ~drums end
    end
    if not score or s.partMask==0 then return end
    s.scoreRev,s.setRev=revise(s.scoreRev),revise(s.setRev)
    start_upload(score,"solo")
    if upload then offer_upload() end
end

local function preview(instrument)
    if not instrument or not s.canPreview then return end
    local clock=audio_clock()
    if not clock then return end
    stop_preview()
    sf.voice_gain(3,s.volume)
    local key=instrument=="ommni" and 40 or 63
    local count=sf.voices(3,{voices.voice(0,0,key,100,550,clock,instrument)})
    previewing=count==1
    s.notice=previewing and "" or "Preview unavailable. Try again."
end

local function manage_action(action,detail)
    local item=selected_catalog()
    local skills=s.rank and s.rank>0
    if action=="catalog" and skills then
        local index=row_index(detail,"row",1,#C.catalog-1)
        if not index then return end
        stop_preview()
        s.catalogIndex, s.confirmLearn=index,nil
        load_visuals()
    elseif action=="preview_choice" and skills then
        preview(item)
    elseif action=="edit" then
        load_visuals()
    elseif action=="cancel_learn" then
        s.confirmLearn=nil
    elseif action=="learn" and skills and not locked() and not pendingLearn and not s.knows[item] and #s.learned<s.slots then
        s.confirmLearn=item
    elseif action=="confirm_learn" and skills and not locked() and s.confirmLearn==item and
        not pendingLearn and not s.knows[item] and #s.learned<s.slots then
        if send("L "..item) then
            pendingLearn=item
            s.confirmLearn=nil
            s.notice="Saving your instrument."
        end
    elseif not locked() and s.knows[item] and s.visuals[item] then
        local appearance=s.visuals[item]
        if action=="set_emote" then
            -- The game's emote picker where the client has it, otherwise a typed name.
            local picker=type(sf.emote_pick)=="function" and sf.emote_pick(item,appearance.emote or "")
            if picker or sf.input("play_emote","Emote or animation for "..menu.instrument(item),appearance.emote or "",48) then
                emoteEditor=item
            else s.notice="The emote editor could not open." end
        elseif action=="clear_emote" and appearance.emote then
            send("M "..item.." -")
        elseif action=="clear_prop" then
            -- the instrument's model is removed with "-"; anything else goes back to it
            local _,_,kind=C.prop(item,appearance)
            if kind=="default" then send("O "..item.."\n-")
            elseif kind=="own" or (appearance.bare and C.models[item]) then send("O "..item) end
        elseif action=="pick_prop" or action=="adjust_prop" then
            local model,placement=C.prop(item,appearance)
            local opened
            if action=="pick_prop" then
                opened=sf.prop_pick(item,placement)
            elseif model then
                opened=sf.prop_adjust(item,model,placement)
            end
            if opened then
                propEditor=item
                -- stand in the playing emote while placing it; prop_adjust_end lets go
                if send("P "..item) then posing=item end
            else s.notice="The attachment editor could not open." end
        end
    end
end

-- "H <held> <playing> <shown>": what the server says this player holds (see send_hold).
local function read_hold(msg)
    local f=sf.split(msg," ",5)
    if #f~=4 then return end
    local function instrument(field) return field~="-" and C.instruments[field] and field or nil end
    if f[4]~="1" and f[4]~="0" and f[4]~="-" then return end
    s.hold={held=instrument(f[2]),playing=instrument(f[3]),shown=f[4]}
end

-- A Learned instruments row's HOLD / PUT AWAY button, on the Play list or the group's list.
local function hold_action(detail)
    local index=row_index(detail,"instruments",s.accessRev,#s.learned)
        or row_index(detail,"group_instr",s.groupRev,#s.learned)
    if index then send("D "..s.learned[index]) end
end

local function play_action(action,detail)
    if s.group or #s.learned==0 then return end
    if action=="instruments" and not locked() then
        local index=row_index(detail,"row",s.accessRev,#s.learned)
        if not index then return end
        stop_preview()
        s.instrument=s.learned[index]
        preferred=s.instrument
        s.notice=""
        save()
    elseif action=="part" and s.score and not locked() then
        -- Row 1 ticks every part, or clears them when all are ticked; the others toggle one channel.
        local index=row_index(detail,"row",s.scoreRev,#s.score.parts+1)
        if not index then return end
        if index==1 then s.partMask=s.partMask==s.score.mask and 0 or s.score.mask
        else s.partMask=s.partMask ~ (1 << (s.score.parts[index-1].channel-1)) end
    elseif action=="pick" then
        pick_song("solo")
    elseif action=="preview" then
        preview(s.instrument)
    elseif action=="perform" and s.score and s.partMask==0 then
        s.notice="Tick at least one part to play."
    elseif action=="perform" and s.score and not locked() and not loading() then
        stop_preview()
        s.advance=nil
        s.dropDrums=s.score.mask & drums~=0 and s.partMask & drums==0
        start_upload(s.score,"solo")
        if upload then offer_upload() end
    elseif action=="stop" then
        s.advance=nil
        if s.read and s.read.scope=="solo" then cancel_read(); s.notice=""
        elseif locked() then send_stop() end
    end
end

-- The REPEAT toggle: solo it is this client's (and saved with the volume); in a group the leader's.
local function repeat_action(detail)
    local on=detail=="on"
    local self=member()
    if self then
        if self.alias~=s.group.leader then s.notice=refusals.loop; return end
        send("W "..(on and 1 or 0))
    else
        s.loop=on
        save()
    end
end

local function group_action(action,detail)
    local self=member()
    if not self then
        if action=="decline" and s.invite then send("J 0")
        elseif #s.learned>0 and not locked() then
            if action=="accept" and s.invite then send("J "..s.invite.alias)
            elseif action=="found" then send("F "..s.instrument) end
        end
        return
    end
    local leader=self.alias==s.group.leader
    if action=="leave" then
        send("V")
    elseif action=="stop_group" then
        -- the leader's STOP stops everyone; anyone else's drops them out of the song under way
        if s.read and s.read.scope=="group" then cancel_read(); s.notice=""
        elseif not leader and s.group.phase=="P" then
            -- DROP OUT leaves an upload of the next song running
            if not self.out then send("S") end
        elseif locked() or (leader and s.group.phase~="I") then send_stop() end
    elseif action=="perform_group" and s.group.phase=="P" and self.out then
        send("U")
    elseif action=="members" then
        -- The leader picks whose parts the parts list deals; everyone else edits their own.
        local index=row_index(detail,"row",s.groupRev,#s.group.members)
        if index and leader then
            local alias=s.group.members[index].alias
            s.partTarget=alias~=self.alias and alias or nil
        end
    elseif action=="parts" and s.group.mask~=0 then
        -- Row 1 is Automatic; each other row ticks or unticks one channel of the member's set. A
        -- change during a song applies from the next one.
        local target=self
        if leader then
            for _,entry in ipairs(s.group.members) do if entry.alias==s.partTarget then target=entry end end
        end
        local channels=menu.channels(s.group.mask)
        local index=row_index(detail,"row",s.groupRev,#channels)
        if not index then return end
        local parts=index>1 and target.parts ~ (1 << (channels[index]-1)) or 0
        local text=parts==0 and "0" or C.channels_text(parts)
        if target~=self then text=text.." "..target.alias end
        if send("N "..text) and target==self then s.partPending=true end
    elseif group_idle() and not locked() then
        local queued=s.gset and #s.gset.rows>0
        if action=="pick_group" and group_pickable() then
            pick_song("group")
        elseif action=="perform_group" and (s.group.phase=="R" or queued) and not loading() then
            stop_preview()
            send("U")
        elseif action=="group_instr" then
            local index=row_index(detail,"row",s.groupRev,#s.learned)
            if index then send("T "..s.learned[index]) end
        elseif action=="search" then
            search()
        elseif action=="invite" and self.alias==s.group.leader then
            local index=row_index(detail,"candidates",s.candidateRev,#s.candidates)
            if index and send("I "..s.candidates[index].alias) then
                s.notice="Invited "..s.candidates[index].name.."."
            end
        end
    end
end

-- The SETLIST tab. Solo, the queue after the loaded song, kept and reordered here; in a group, the
-- server's list, which the leader reorders and from which a member may remove their own songs.
local function setlist_action(action,detail)
    local rows=s.group and (s.gset and s.gset.rows or {}) or s.queue
    local self=member()
    if action=="setrows" then
        local index=row_index(detail,"row",s.setRev,#rows)
        if index then s.setKey=rows[index].key end
        return
    elseif action=="cue" then
        if s.read and s.read.scope=="cue" then cancel_read(); s.notice=""
        else pick_song("cue") end
        return
    elseif action=="set_play" then
        if s.group then group_action("perform_group","") else play_action("perform","") end
        return
    end
    local at
    for i,entry in ipairs(rows) do if entry.key==s.setKey then at=i end end
    if not at or (action~="set_up" and action~="set_down" and action~="set_remove") then return end
    if s.group then
        local op=action=="set_up" and "u" or action=="set_down" and "d" or "r"
        if op~="r" and self and self.alias~=s.group.leader then s.notice=refusals.leader; return end
        send("B "..rows[at].key.." "..op)
    else
        local to=action=="set_up" and at-1 or action=="set_down" and at+1 or nil
        if action=="set_remove" then
            table.remove(s.queue,at)
            s.setKey=nil
        elseif to>=1 and to<=#s.queue then
            s.queue[at],s.queue[to]=s.queue[to],s.queue[at]
        end
        s.setRev=revise(s.setRev)
    end
end

local function reset_character()
    cancel_read()
    update_group("W 0")
    stop_preview()
    clear_visual_ack()
    pendingPick,pendingLearn,propEditor,emoteEditor=nil,nil,nil,nil
    ownId,upload=nil,nil
    s.rank,s.slots,s.accessMessage,s.instrument,s.confirmLearn,s.invite=nil,nil,nil,nil,nil,nil
    s.learned,s.knows,s.visuals={},{},{}
    s.hold=nil
    s.accessRev=revise(s.accessRev)
    s.notice=""
end

return {
    open=function()
        preferences()
        up=true
        send("Q")
        draw()
    end,
    close=function()
        up=false
        s.confirmLearn=nil
        stop_preview()
    end,
    action=function(action,detail)
        if not up then return end
        if action=="play" or action=="manage" or action=="group" or action=="setlist" then
            s.tab=action
            s.confirmLearn=nil
            s.notice=""
            stop_preview()
            if action=="group" then search() end
            if action=="manage" then load_visuals() end
        elseif action=="volume" then
            local volume=C.uint(detail,100)
            if volume then s.volume=volume; save() end
        elseif action=="mute" then
            s.muted=detail=="on"
            save()
        elseif action=="hold" then hold_action(detail)
        elseif action=="repeat" then repeat_action(detail)
        elseif s.tab=="manage" then manage_action(action,detail)
        elseif s.tab=="group" then group_action(action,detail)
        elseif s.tab=="setlist" then setlist_action(action,detail)
        else play_action(action,detail) end
        draw()
    end,
    text=function(key,value)
        local item=emoteEditor
        emoteEditor=nil
        if key~="play_emote" or not item or not s.knows[item] then return end
        if not emote_name(value) then
            s.notice="Enter an emote or animation name using letters, digits, and underscores."
        else send("M "..item.." "..value) end
        draw()
    end,
    text_cancel=function(key)
        if key=="play_emote" then emoteEditor=nil end
    end,
    emote_pick=function(key,name)
        local item=emoteEditor
        emoteEditor=nil
        if not item or key~=item or not s.knows[item] or not emote_name(name) then return end
        send("M "..item.." "..name)
        draw()
    end,
    emote_pick_cancel=function(key)
        if key==emoteEditor then emoteEditor=nil end
    end,
    prop_adjust_end=function(key)
        if posing then send("P -") end
        posing=nil
        if key==propEditor then propEditor=nil end
        draw()
    end,
    prop_adjust=function(key,value)
        local item=propEditor
        if not item or key~=item or not s.knows[item] then return end
        local prop=sf.split(value,"|",3)
        if #prop==2 and #prop[1]>0 and #prop[2]>0 then send("O "..item.."\n"..value) end
        draw()
    end,
    file_pick=function(name,size)
        local pick=pendingPick
        pendingPick=nil
        if not valid_pick(pick) then sf.file_close(); return end
        pick.name=sf.clean(name,48)
        if pick.name=="" then pick.name="Untitled" end
        local result=midi.open(sf.file_read,tonumber(size))
        if result=="more" then
            s.read=pick
            s.notice=""
            sf.timer("read",100)
        else
            sf.file_close()
            s.notice=refusals[result] or refusals.invalid
        end
        draw()
    end,
    file_pick_cancel=function(reason)
        pendingPick=nil
        if reason~="" then s.notice=refusals[reason] or refusals.unreadable; draw() end
    end,
    message=function(msg)
        local kind=msg:sub(1,2)
        if msg=="K" then reset_character()
        elseif kind=="A " then read_access(msg)
        elseif kind=="W " then update_group(msg)
        elseif kind=="I " then read_invite(msg)
        elseif msg=="D" or msg:sub(1,2)=="D\n" then read_candidates(msg)
        elseif kind=="Y " then read_visuals(msg)
        elseif kind=="H " then read_hold(msg)
        elseif kind=="L " then read_set(msg)
        elseif kind=="U " then
            local token=C.uint(msg:sub(3),999)
            if token then upload_cue(token) end
        elseif kind=="F " then
            -- Our solo song played to its end: the next queued one follows after a short pause.
            local id=C.uint(msg:sub(3),99)
            if id and (id==ownId or id==lastOwn) and not s.group and (#s.queue>0 or s.loop and s.score) then
                s.advance=now()+4000
                sf.timer("set",500)
            end
        elseif kind=="G " and upload and upload.stage=="waiting" then
            local id=C.uint(msg:sub(3),99)
            if not id or id==0 then return end
            if upload.scope=="solo" then ownId=id end
            upload.id=id
            upload.stage,upload.next,upload.deadline="sending",1,now()+15000
            sf.timer("upload",200)
            s.notice=""
        elseif kind=="R " then
            local reason=msg:sub(3)
            -- A refusal answers an offer still waiting (or a stop being retried). Once sending, the
            -- server ends an upload it refused with E <id>, so a refusal of anything else (a cue, a
            -- part, a setlist edit) leaves the upload running.
            if upload and (upload.stage=="waiting" or upload.stage=="stopping") then upload=nil end
            -- a song the server would not queue is not kept here either
            if reason=="setlist_full" or reason=="too_long" then
                for token,cue in pairs(s.cued) do if not cue.seen then s.cued[token]=nil end end
            end
            pendingLearn=nil
            s.notice=refusals[reason] or "The server refused this request."
        elseif kind=="B " then
            local id=begin(msg)
            if id and id==ownId then ack_visuals(id) end
        elseif kind=="C " then receive(msg); return
        elseif kind=="P " then position(msg); return
        elseif kind=="O " then reroute(msg); return
        elseif kind=="E " then
            local id=C.uint(msg:sub(3),99)
            if not id then return end
            if id==ownId then
                lastOwn,ownId=ownId,nil
                upload=nil
                s.notice="Performance ended."
            elseif upload and upload.id==id then upload=nil end
            clear_visual_ack(id)
            local performance=find(id)
            if performance then drop(performance) end
        else return end
        draw()
    end,
    timer=function(id)
        if id=="prefs" then
            preferencesPending=false
            store_preferences()
            draw()
        elseif id=="visual" and visualAck then
            ack_visuals(visualAck)
        elseif id=="autostart" then
            autostart_tick()
            draw()
        elseif id=="set" then
            if s.cueRetry then upload_cue(s.cueRetry.token) end
            if s.advance then
                -- wait out the pause and the end of our last song, for at most fifteen seconds
                if s.group or (#s.queue==0 and not (s.loop and s.score)) or now()>s.advance+15000 then s.advance=nil
                elseif now()<s.advance or locked() or loading() then sf.timer("set",500)
                else
                    s.advance=nil
                    next_solo()
                end
            end
            draw()
        elseif id=="read" and s.read then
            local pick=s.read
            if not valid_pick(pick) then
                cancel_read()
                draw()
                return
            end
            local prior=midi.progress
            local result=midi.step(midi.SLICE)
            if result=="more" then
                sf.timer("read",100)
                if prior~=midi.progress then draw() end
            else
                local score={name=pick.name,ms=midi.ms,notes=midi.notes,chunks=midi.chunks,parts={},mask=0,bytes=0}
                for _,channel in ipairs(midi.channels) do
                    score.parts[#score.parts+1]={channel=channel,program=midi.programs[channel],notes=midi.counts[channel]}
                    score.mask=score.mask | (1 << (channel-1))
                end
                for _,text in ipairs(score.chunks) do score.bytes=score.bytes+#text end
                cancel_read()
                if result~="done" then
                    s.notice=refusals[result] or refusals.invalid
                elseif pick.scope=="solo" then
                    s.score,s.partMask=score,score.mask
                    s.scoreRev=revise(s.scoreRev)
                    s.notice=""
                elseif pick.scope=="cue" then
                    s.notice=""
                    add_cue(score)
                else
                    start_upload(score,"group")
                    if upload then offer_upload() end
                end
                draw()
            end
        elseif id=="upload" and upload then
            upload_tick()
            draw()
        elseif id=="play" then
            playingTimer=false
            local clock=audio_clock()
            local wall=now()
            local changed=(clock~=nil)~=audible
            for i=1,2 do
                local performance=groups[i]
                if performance then
                    if wall-performance.seen>8000 and performance.base then
                        sf.voice_stop(performance.group)
                        performance.base,performance.pos,performance.held,performance.quiet=nil,nil,false,true
                        changed=true
                    elseif clock then play(performance,clock,groups[3-i] and 1 or 2)
                    else performance.base=nil end
                end
            end
            if changed then draw() end
            arm_play()
        end
    end,
}
