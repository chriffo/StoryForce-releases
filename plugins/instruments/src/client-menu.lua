local menu = {}
local width, height, margin = 5400, 4390, 200
local inner = width - 2*margin

function menu.instrument(id)
    local row = C.catalog[C.instruments[id]]
    return row and row[2] or "Choose an instrument"
end

-- General MIDI program names, so a score's parts can be told apart.
local programNames = {
    "Grand Piano", "Bright Piano", "Electric Grand", "Honky-tonk Piano", "Electric Piano 1", "Electric Piano 2", "Harpsichord", "Clavinet",
    "Celesta", "Glockenspiel", "Music Box", "Vibraphone", "Marimba", "Xylophone", "Tubular Bells", "Dulcimer",
    "Drawbar Organ", "Percussive Organ", "Rock Organ", "Church Organ", "Reed Organ", "Accordion", "Harmonica", "Tango Accordion",
    "Nylon Guitar", "Steel Guitar", "Jazz Guitar", "Clean Guitar", "Muted Guitar", "Overdriven Guitar", "Distortion Guitar", "Guitar Harmonics",
    "Acoustic Bass", "Fingered Bass", "Picked Bass", "Fretless Bass", "Slap Bass 1", "Slap Bass 2", "Synth Bass 1", "Synth Bass 2",
    "Violin", "Viola", "Cello", "Contrabass", "Tremolo Strings", "Pizzicato Strings", "Harp", "Timpani",
    "Strings 1", "Strings 2", "Synth Strings 1", "Synth Strings 2", "Choir Aahs", "Voice Oohs", "Synth Voice", "Orchestra Hit",
    "Trumpet", "Trombone", "Tuba", "Muted Trumpet", "French Horn", "Brass Section", "Synth Brass 1", "Synth Brass 2",
    "Soprano Sax", "Alto Sax", "Tenor Sax", "Baritone Sax", "Oboe", "English Horn", "Bassoon", "Clarinet",
    "Piccolo", "Flute", "Recorder", "Pan Flute", "Blown Bottle", "Shakuhachi", "Whistle", "Ocarina",
    "Square Lead", "Saw Lead", "Calliope Lead", "Chiff Lead", "Charang Lead", "Voice Lead", "Fifths Lead", "Bass Lead",
    "New Age Pad", "Warm Pad", "Polysynth Pad", "Choir Pad", "Bowed Pad", "Metallic Pad", "Halo Pad", "Sweep Pad",
    "Rain", "Soundtrack", "Crystal", "Atmosphere", "Brightness", "Goblins", "Echoes", "Sci-fi",
    "Sitar", "Banjo", "Shamisen", "Koto", "Kalimba", "Bagpipe", "Fiddle", "Shanai",
    "Tinkle Bell", "Agogo", "Steel Drums", "Woodblock", "Taiko Drum", "Melodic Tom", "Synth Drum", "Reverse Cymbal",
    "Fret Noise", "Breath Noise", "Seashore", "Bird Tweet", "Telephone", "Helicopter", "Applause", "Gunshot",
}

function menu.channel(channel, parts)
    if channel == 0 then return "Automatic" end
    local part = parts and parts[channel]
    if channel == 10 then return "Ch 10  Drums" end
    if part then return "Ch "..channel.."  "..programNames[part.program+1] end
    return "Channel "..channel
end

local function notes(part)
    return part and (part.notes..(part.notes==1 and " note" or " notes")) or ""
end

function menu.channels(mask)
    local parts = {0}
    for channel=1,16 do
        if mask & (1 << (channel-1)) ~= 0 then parts[#parts+1]=channel end
    end
    return parts
end

local function duration(ms)
    local seconds = ms//1000
    local tail = seconds%60
    return (seconds//60)..":"..(tail<10 and "0" or "")..tail
end

local function line(doc, y, x, w)
    doc[#doc+1] = "line|"..(x or margin).."|"..y.."|"..(w or inner).."|245"
end

local function button(doc, id, label, enabled, primary)
    doc[#doc+1] = "seg|b|"..id.."|"..(primary and "p" or "m").."|"..(enabled and 1 or 0).."|"..label
    doc[#doc+1] = "seg|g|85"
end

-- REPEAT: a song that plays to its end starts again, or with a setlist goes to the back of it.
local function repeat_toggle(doc, on, enabled)
    doc[#doc+1] = "seg|g|170"
    doc[#doc+1] = "seg|o|repeat|"..(on and 1 or 0).."|"..(enabled and 1 or 0).."|REPEAT"
end

local function label(doc, x, y, w, tone, value)
    doc[#doc+1] = "txt||"..x.."|"..y.."|"..w.."|l|2|55|"..tone.."|"..sf.clean(value,96)
end

local function paragraph(doc, x, y, w, tone, value)
    doc[#doc+1] = "para||"..x.."|"..y.."|"..w.."|400|l|2|52|"..tone.."|"..value
end

local function list(doc, id, x, y, w, h, selected, rev)
    doc[#doc+1] = "list|"..id.."|"..x.."|"..y.."|"..w.."|"..h.."|240|"..
        (selected or 0).."|0|"..(rev or 1)
end

-- Tick boxes on rows arrived in the same runtime as sf.emote_pick; an older one gets text marks.
local tickBoxes = type(sf.emote_pick) == "function"

local function row(doc, name, detail, tone, action, actionLabel, ticked)
    local check = ""
    if ticked ~= nil then
        if tickBoxes then check = ticked and "|1" or "|0"
        else name = (ticked and "[x] " or "[  ] ")..name end
    end
    doc[#doc+1] = "row|"..(tone or "text").."|"..sf.clean(name,96).."|"..sf.clean(detail or "",48)..
        "|"..(action or "").."|"..(actionLabel or "").."||"..check
end

-- Model rows arrived with the plugin model art; an older host refuses the whole document, so ask.
local previews = type(sf.scene_supports) == "function" and sf.scene_supports("model")

-- The model a character would hold (an md3 of its own, else the instrument's), for the preview.
local function preview_model(id, visuals)
    local model = C.prop(id, visuals or {})
    if model and model:sub(-4) == ".md3" then return model end
    return C.models[id] and C.models[id][1]
end

-- A Learned instruments row's toggle: HOLD takes the instrument out (its emote and model, no
-- music), PUT AWAY puts it back. While performing, only the instrument playing has one, and it
-- hides or shows the model (for an instrument the map already has); none when it has no model.
local function hold_button(s, id)
    local h = s.hold or {}
    if h.playing then
        if h.playing ~= id or h.shown == "-" then return end
        return "hold", h.shown == "1" and "PUT AWAY" or "HOLD"
    end
    return "hold", h.held == id and "PUT AWAY" or "HOLD"
end

local function access_hint(s)
    if not s.rank then return "Waiting for the server." end
    if s.rank==0 then return "Buy the Instruments skill in Force > More Powers to learn an instrument." end
    return "Learn your first instrument in Manage."
end

local function play(doc, s)
    if s.group then
        paragraph(doc, margin, 920, inner, "text", "You are in a group. Choose a score or manage its performance in Group.")
        line(doc, 1380)
        button(doc, "group", "OPEN GROUP", true, true)
        return
    end
    if #s.learned==0 then
        paragraph(doc, margin, 920, inner, "text", access_hint(s))
        if s.rank and s.rank>0 then
            line(doc, 1380)
            button(doc, "manage", "MANAGE INSTRUMENTS", true, true)
        end
        return
    end

    label(doc, margin, 900, inner, "field", "Solo score")
    local score = s.score and (s.score.name.." / "..duration(s.score.ms)) or "Choose a MIDI file to perform."
    local reading = s.read and s.read.scope=="solo"
    if reading then score = "Reading "..s.read.name.." / "..midi.progress.."%" end
    label(doc, margin, 1090, inner, "text", score)
    line(doc, 1280)
    button(doc, "pick", "PICK SONG", not s.busy and not s.picking)
    button(doc, "perform", "PERFORM", s.score and s.partMask~=0 and not s.busy and not s.loading, true)
    button(doc, "stop", reading and "CANCEL READ" or "STOP", s.busy or reading)
    repeat_toggle(doc, s.repeating, true)
    local right, rightWidth = 2770, width - margin - 2770
    label(doc, margin, 1620, 2420, "field", "Learned instruments")
    local selected
    for i, id in ipairs(s.learned) do if s.instrument==id then selected=i end end
    list(doc, "instruments", margin, 1790, 2420, 1200, selected, s.accessRev)
    for _, id in ipairs(s.learned) do
        local action, actionLabel = hold_button(s, id)
        row(doc, menu.instrument(id), C.catalog[C.instruments[id]][3], nil, action, actionLabel)
    end
    label(doc, right, 1620, rightWidth, "field", "Parts to play")
    if s.score then
        local summary = {}
        for _, part in ipairs(s.score.parts) do summary[part.channel] = part end
        list(doc, "part", right, 1790, rightWidth, 1200, 0, s.scoreRev)
        row(doc, "All parts", notes({notes=s.score.notes}), nil, nil, nil, s.partMask==s.score.mask)
        for _, part in ipairs(s.score.parts) do
            local on = s.partMask & (1 << (part.channel-1)) ~= 0
            row(doc, menu.channel(part.channel, summary), notes(part), on and "text" or "muted", nil, nil, on)
        end
    else
        paragraph(doc, right, 1810, rightWidth, "muted", "Pick a song, then tick the parts your instrument plays.")
    end
    line(doc, 3070)
    button(doc, "preview", "PREVIEW", s.canPreview)
    if #s.queue>0 then
        doc[#doc+1] = "seg|g|170"
        doc[#doc+1] = "seg|t|2|50|muted|"..sf.clean("Up next: "..s.queue[1].name..
            (#s.queue>1 and "  +"..(#s.queue-1) or ""), 80)
    end
end

local function manage(doc, s)
    if not s.rank or s.rank==0 then
        paragraph(doc, margin, 920, inner, "text", access_hint(s))
        return
    end

    local right, rightWidth = 2770, width - margin - 2770
    label(doc, margin, 900, inner, "field", "Instruments learned  "..#s.learned.." / "..s.slots)
    local item = C.catalog[s.catalogIndex+1]
    local shown = previews and preview_model(item[1], s.visuals[item[1]])
    list(doc, "catalog", margin, 1100, 2420, shown and 1200 or 2160, s.catalogIndex)
    for index=2,#C.catalog do
        local id, name = C.catalog[index][1], C.catalog[index][2]
        row(doc, name, s.knows[id] and "Learned" or "", s.knows[id] and "accent" or "text")
    end
    if shown then
        doc[#doc+1] = "spr||"..margin.."|2380|2420|1000|white|0A121CB4||"
        doc[#doc+1] = "model|"..margin.."|2380|2420|1000|"..shown.."|30|s"
    end
    label(doc, right, 1120, rightWidth, "text", item[2])
    label(doc, right, 1330, rightWidth, "muted", item[3])
    if not s.knows[item[1]] then
        if s.confirmLearn==item[1] then
            paragraph(doc, right, 1600, rightWidth, "notice", "Learning this instrument permanently commits one slot on this character.")
            line(doc, 2080, right, rightWidth)
            button(doc, "confirm_learn", "CONFIRM", not s.busy, true)
            button(doc, "cancel_learn", "CANCEL", true)
        elseif #s.learned<s.slots then
            paragraph(doc, right, 1600, rightWidth, "muted", "Choose an instrument to fill one of this character's permanent slots.")
            line(doc, 2080, right, rightWidth)
            button(doc, "learn", "LEARN", not s.busy and not s.learnPending, true)
            button(doc, "preview_choice", "PREVIEW", s.canPreview)
        else
            local hint = s.rank<3 and "All slots are filled. Raise Instruments in Force > More Powers to unlock more slots." or
                "All five instrument slots are filled."
            paragraph(doc, right, 1600, rightWidth, "muted", hint)
            line(doc, 2080, right, rightWidth)
            button(doc, "preview_choice", "PREVIEW", s.canPreview)
        end
        return
    end

    local visuals, available = s.visuals[item[1]], not s.busy
    if not visuals then
        label(doc, right, 1620, rightWidth, "muted", "Loading performance appearance.")
        line(doc, 1880, right, rightWidth)
        button(doc, "edit", "REFRESH", available)
        return
    end
    label(doc, right, 1630, rightWidth, "field", "Playing emote")
    label(doc, right, 1840, rightWidth, "text", visuals.emote or "Instrument default")
    line(doc, 2040, right, rightWidth)
    button(doc, "set_emote", "CHANGE", available)
    button(doc, "clear_emote", "DEFAULT", available and visuals.emote)
    label(doc, right, 2370, rightWidth, "field", "Performance attachment")
    local model, _, kind = C.prop(item[1], visuals)
    local path = model and sf.split(model, "/", 32)
    local modelLabel = kind=="default" and "Instrument model" or path and path[#path] or "No attachment"
    if #modelLabel>32 then modelLabel=modelLabel:sub(1,29).."..." end
    label(doc, right, 2580, rightWidth, "text", modelLabel)
    line(doc, 2790, right, rightWidth)
    local restore = C.models[item[1]] and (kind=="own" or visuals.bare)
    button(doc, "pick_prop", kind=="own" and "REPLACE" or "PICK MODEL", available)
    button(doc, "adjust_prop", "ADJUST", available and model)
    button(doc, "clear_prop", restore and "DEFAULT" or "REMOVE", available and (model or restore))
end

local function group_lobby(doc, s)
    if s.invite then
        label(doc, margin, 900, inner, "notice", s.invite.name.." invited you to play in a group.")
        line(doc, 1140)
        button(doc, "accept", "ACCEPT", #s.learned>0 and not s.busy, true)
        button(doc, "decline", "DECLINE", true)
    end
    local y = s.invite and 1510 or 900
    if #s.learned==0 then
        paragraph(doc, margin, y, inner, "text", access_hint(s))
        return
    end
    paragraph(doc, margin, y, inner, "text", "A duet needs at least one rank 2 musician. An ensemble of three or more needs a rank 3 musician. Any trained musician can create a group.")
    label(doc, margin, y+400, inner, "muted", "Your instrument: "..menu.instrument(s.instrument))
    line(doc, y+630)
    button(doc, "found", "CREATE GROUP", not s.busy, true)
end

-- What a group's PERFORM does now: start the staged score, or with none, play the setlist. A member
-- sitting out the song under way has REJOIN, which plays them from the next song.
local function group_perform(s)
    local g, set = s.group, s.gset
    local self = g.members[g.selfIndex]
    if g.phase=="P" and self.out then return not s.busy, "REJOIN" end
    local queued = set and #set.rows>0
    local missingPart
    for _,entry in ipairs(g.members) do
        if entry.parts~=0 and g.mask & entry.parts~=entry.parts then missingPart=entry.name; break end
    end
    local free = #g.members>1 and not s.busy and not s.loading
    local ready = free and (g.phase=="R" and not missingPart or g.phase=="I" and queued)
    local title = g.phase=="I" and queued and "PLAY SET" or
        (g.phase=="R" and set and set.autoAt and "START NOW") or "PERFORM"
    return ready, title, missingPart
end

-- The seconds left before a counting-down set starts its next song by itself.
local function countdown(s)
    local set = s.gset
    if not (set and set.autoAt and s.group.phase=="R") then return end
    return math.max(0, (set.autoAt - math.floor((sf.now() or 0)*1000) + 999)//1000)
end

local function group(doc, s)
    local g = s.group
    if not g then group_lobby(doc,s); return end
    local right, rightWidth = 2770, width - margin - 2770
    local member = g.members[g.selfIndex]
    local target = s.target or member
    local leader = member.alias==g.leader
    local idle = g.phase=="I" or g.phase=="R"
    local set = s.gset
    local score = g.ms~=0 and g.filename.." / "..duration(g.ms) or "Any member can pick a MIDI file."
    local left = countdown(s)
    if g.phase=="P" then score = "Performing "..score
    elseif g.phase=="L" then score = "Sharing "..score
    elseif left then score = g.filename.." starts in "..left.." s"
    elseif s.read and s.read.scope=="group" then score = "Reading "..s.read.name.." / "..midi.progress.."%" end
    if set and set.staged then score = score.."  /  Next: "..set.staged
    elseif set and #set.rows>0 and g.phase~="I" then score = score.."  /  Next: "..set.rows[1].title end
    label(doc, margin, 900, inner, "text", score)
    line(doc, 1090)
    local ready, performLabel, missingPart = group_perform(s)
    local reading = s.read and s.read.scope=="group"
    button(doc, "pick_group", "PICK SONG", menu.pickable() and not s.busy and not s.picking)
    button(doc, "perform_group", performLabel, ready, true)
    -- The leader's STOP stops everyone; any other member's drops them out of the song under way.
    local stopLabel, stopOn
    if reading then stopLabel, stopOn = "CANCEL READ", true
    elseif leader then stopLabel, stopOn = g.phase=="R" and "CLEAR SCORE" or "STOP", g.phase~="I" or s.busy
    elseif g.phase=="P" then stopLabel, stopOn = "DROP OUT", not member.out
    else stopLabel, stopOn = "STOP", s.busy end
    button(doc, "stop_group", stopLabel, stopOn)
    button(doc, "leave", "LEAVE GROUP", true)
    repeat_toggle(doc, s.repeating, leader)

    -- The leader selects a member here to deal that member's parts in the list beside it.
    label(doc, margin, 1450, 2420, "field", "Group members")
    local targetIndex = g.selfIndex
    for i, entry in ipairs(g.members) do if entry.alias==target.alias then targetIndex=i end end
    list(doc, "members", margin, 1620, 2420, 720, targetIndex, s.groupRev)
    for _, entry in ipairs(g.members) do
        local title = entry.name
        if entry.alias==member.alias then title=title.." (you)"
        elseif entry.alias==g.leader then title=title.." (leader)" end
        local part = entry.parts~=0 and " / "..C.channels_text(entry.parts) or " / Auto"
        if entry.out then part = " / Sitting out" end
        row(doc,title,menu.instrument(entry.instrument)..part, entry.out and "muted" or nil)
    end

    local own = target.alias==member.alias
    label(doc, right, 1450, rightWidth, "field", own and "Your MIDI parts" or target.name.."'s MIDI parts")
    if g.mask~=0 then
        local parts = menu.channels(g.mask)
        list(doc, "parts", right, 1620, rightWidth, 720, 0, s.groupRev)
        local help = own and (leader and "Tick your parts, or select a member to deal theirs." or
            "Tick the channels you play, or leave it automatic.") or "Tick the channels "..target.name.." plays."
        if g.phase=="P" then help = "Changes apply from the next song."
        elseif target.parts~=0 and g.mask & target.parts~=target.parts then help="Untick parts this score does not have." end
        for _,channel in ipairs(parts) do
            local assigned={}
            for _,entry in ipairs(g.members) do
                if channel~=0 and entry.parts & (1 << (channel-1))~=0 and entry.alias~=target.alias then
                    assigned[#assigned+1]=entry.name
                end
            end
            local on = channel==0 and target.parts==0 or channel~=0 and target.parts & (1 << (channel-1))~=0
            row(doc, menu.channel(channel, g.parts),
                #assigned>0 and table.concat(assigned, ", ") or notes(g.parts[channel]), on and "text" or "muted", nil, nil, on)
        end
        label(doc, right, 2350, rightWidth, "muted", help)
    else
        paragraph(doc, right, 1640, rightWidth, "muted", "MIDI parts appear after the score has been shared.")
    end

    label(doc, margin, 2460, 2420, "field", "Your instrument")
    local selected
    for i,id in ipairs(s.learned) do if member.instrument==id then selected=i end end
    list(doc, "group_instr", margin, 2630, 2420, 720, selected, s.groupRev)
    for _,id in ipairs(s.learned) do row(doc, menu.instrument(id), nil, nil, hold_button(s, id)) end

    if member.alias==g.leader then
        label(doc, right, 2460, rightWidth, "field", "Invite nearby musicians")
        if #s.candidates>0 then
            list(doc, "candidates", right, 2630, rightWidth, 480, 0, s.candidateRev)
            for _,entry in ipairs(s.candidates) do
                row(doc, entry.name, nil, nil, idle and "invite" or nil, idle and "INVITE" or nil)
            end
        else
            label(doc, right, 2660, rightWidth, "muted", "No eligible musicians listed.")
        end
        line(doc, 3130, right, rightWidth)
        button(doc, "search", "REFRESH NEARBY", idle)
    end
    if g.phase=="R" then
        if #g.members<2 then return "Invite another musician to perform." end
        if missingPart then return missingPart.." has ticked a part this score does not have." end
    end
end

-- SETLIST: the songs that follow the current one. Solo, the queue kept on this client; in a group,
-- the server's list, ordered by the leader. Selecting a row is what UP, DOWN and REMOVE act on.
local function setlist(doc, s)
    local g, set, rows = s.group, s.gset, s.setRows
    local member = g and g.members[g.selfIndex]
    local leader = member and member.alias==g.leader
    if #s.learned==0 then
        paragraph(doc, margin, 920, inner, "text", access_hint(s))
        return
    end
    local now
    if g then
        local left = countdown(s)
        now = g.ms==0 and "No group score loaded." or
            (g.phase=="P" and "Performing " or "Loaded ")..g.filename.." / "..duration(g.ms)
        if left then now = g.filename.." starts in "..left.." s" end
        if set and set.staged then now = now.."  /  Next: "..set.staged end
    else
        now = s.score and ((s.busy and "Performing " or "Loaded ")..s.score.name.." / "..duration(s.score.ms))
            or "No song loaded. The first song you cue is loaded to perform."
    end
    local reading = s.read and s.read.scope=="cue"
    if reading then now = "Reading "..s.read.name.." / "..midi.progress.."%" end
    label(doc, margin, 900, inner, "field", g and "Group setlist" or "Your setlist")
    label(doc, margin, 1090, inner, "text", now)
    line(doc, 1280)
    local at = s.setAt
    local arrange = at and (not g or leader)
    button(doc, "cue", reading and "CANCEL READ" or "CUE SONG", reading or (not s.picking and s.setCount<8))
    button(doc, "set_up", "UP", arrange and at>1)
    button(doc, "set_down", "DOWN", arrange and at<#rows)
    button(doc, "set_remove", "REMOVE", at and (not g or leader or rows[at].alias==member.alias))
    if g then
        local ready, title = group_perform(s)
        button(doc, "set_play", title, ready, true)
    else
        button(doc, "set_play", "PERFORM", s.score and s.partMask~=0 and not s.busy and not s.loading, true)
    end
    repeat_toggle(doc, s.repeating, not g or leader)
    label(doc, margin, 1620, inner, "field", "Up next  "..#rows.." / "..(g and 12 or 8))
    if #rows>0 then
        list(doc, "setrows", margin, 1790, inner, 1250, at or 0, s.setRev)
        for _, entry in ipairs(rows) do
            local detail = duration(entry.ms)
            if g then
                local owner = "?"
                for _, m in ipairs(g.members) do if m.alias==entry.alias then owner=m.name end end
                detail = detail.."  "..owner
            end
            row(doc, entry.title or entry.name, detail)
        end
    else
        paragraph(doc, margin, 1810, inner, "muted", "CUE SONG reads a MIDI file into the setlist. You can keep cueing while a song plays.")
    end
    local hint = not g and "Each song starts by itself a few seconds after the one before it ends. REPEAT loops the set." or
        leader and "Select a song to move or remove it. The set plays on until STOP. REPEAT loops it." or
        "The leader sets the order. You can remove the songs you cued."
    label(doc, margin, 3120, inner, "muted", hint)
end

function menu.draw(s)
    local doc = {"SCN1", "panel|"..width.."|"..height.."|c", "title|INSTRUMENTS"}
    line(doc, 490)
    button(doc, "play", "PLAY", true, s.tab=="play")
    button(doc, "manage", "MANAGE", true, s.tab=="manage")
    button(doc, "group", s.invite and "GROUP (INVITATION)" or "GROUP", true, s.tab=="group")
    button(doc, "setlist", "SETLIST", true, s.tab=="setlist")
    doc[#doc+1] = "rule|200|815|5000|h|58657780"

    local hint
    if s.tab=="manage" then manage(doc,s)
    elseif s.tab=="group" then hint=group(doc,s)
    elseif s.tab=="setlist" then setlist(doc,s)
    else play(doc,s) end

    doc[#doc+1] = "rule|200|3430|5000|h|58657780"
    line(doc, 3510)
    doc[#doc+1] = "seg|t|2|50|muted|Volume"
    doc[#doc+1] = "seg|g|85"
    doc[#doc+1] = "seg|r|volume|"..s.volume.."|0|100|1|1|1550"
    doc[#doc+1] = "seg|g|85"
    doc[#doc+1] = "seg|t|2|50|text|"..s.volume
    doc[#doc+1] = "seg|g|290"
    doc[#doc+1] = "seg|o|mute|"..(s.muted and 1 or 0).."|1|MUTE ALL"
    label(doc, margin, 3780, inner, s.audioError and "bad" or "muted",
        s.audioError or (#s.nearby>0 and "Playing: "..table.concat(s.nearby,", ") or "No nearby performers"))

    local notice = s.sending or (s.notice~="" and s.notice) or hint
    if notice then doc[#doc+1] = "status|notice|"..sf.clean(notice,96) end
    return sf.scene(table.concat(doc,"\n"))
end

return menu
