-- Deadlines use monotonic milliseconds. Only a local player action can request a spell.
local M = {}
M.styles = {"Timed CCH", "Staggered CCH", "Call relay", "Fast tank", "Group heal", "Spot heal", "HoT", "Cure"}
M.hidden = "Hidden UCS"
function M.validRoom(name)
    return type(name)=="string" and #name<=24 and name:match("^[A-Za-z][A-Za-z0-9]*$")~=nil
end
M.channels = {"Raid", "Group", "Tell next", "Silent", M.hidden}
-- The chat client supplies the speaker. These literals also narrow the host's chat events.
M.calls = {heal="Healing ", skip="Skipping ", relay="Handoff for ", sos="Extra heals needed on ", cover="Cover ",
    manual="LL ",test="Lifeline test ",status="Availability ",check="Ready check ",reply="Ready reply ",begin="Chain started "}
local oldCalls = {heal="Healing on ", skip="SKIP on ", relay="CALL on ", sos=M.calls.sos}
local function contains(list, value)
    for _, v in ipairs(list) do if v == value then return true end end
end

local function name(value)
    return type(value) == "string" and #value <= 32 and value:match("^[A-Za-z]+$") ~= nil
end

local function same(a,b)
    return a and b and a:lower() == b:lower()
end

local function clean(s)
    return type(s) == "string" and s:match("^%s*(.-)%s*$") or ""
end
local function ms(seconds) return math.floor(seconds*1000+0.5) end

-- A short change detector for plan-specific hotbuttons and calls. It is not an identity check.
function M.tag(s)
    local n = 5381
    for i = 1, #s do n = (33 * n + s:byte(i)) & 0xffffffff end
    return ("%08x"):format(n)
end

-- Social text is data. Only these tokens expand, and chat is compared literally.
M.formatKeys={"fmtHeal","fmtSkip","fmtReady","fmtDecline","fmtIncoming","fmtNext"}
local formatDefaults={
    fmtHeal="LL {slot} CH on {tank} - {next} next",
    fmtSkip="LL {slot} Skip on {tank} - {next} next",
    fmtReady="LL {slot} Ready on {tank}",
    fmtDecline="LL {slot} Not ready on {tank}",
    fmtIncoming="{marker} INC CH on %T {marker}",
    fmtNext="{marker} {next} you're next!! {marker}"
}
local function parseFormat(key,text)
    if text==nil or text=="" then return "" end
    if type(text)~="string" or #text>96 or text:find("%c") then return nil,"Use up to 96 characters on one line." end
    text=clean(text):gsub(" +"," ")
    if text=="" or text==formatDefaults[key] then return "" end
    local tokens={}
    local literal=text:gsub("%%T"," "):gsub("{(%a+)}",function(token)
        if token=="slot" or token=="marker" or token=="tank" or token=="next" or token=="healer" then
            tokens[token]=true
            return ""
        end
    end)
    if literal:find("[^%w .,:!?_+%-%*<>=()%[%]'&]") then
        return nil,"Check tokens and punctuation. Omit the slash command."
    end
    if not tokens.slot and not tokens.marker then return nil,"Include {slot} or {marker}." end
    if key~="fmtNext" and not tokens.tank and not text:find("%T",1,true) then return nil,"Include {tank} or %T." end
    if (key=="fmtHeal" or key=="fmtSkip" or key=="fmtNext") and not tokens.next then
        return nil,"Include {next} for the handoff."
    end
    return text
end

local function macroText(plan,i,who,successor,received)
    -- A paired roster can have one more slot on the other lane. Both use the same tank.
    local values={slot=tostring(i),marker=tostring(i):rep(5),tank=plan.targets[i] or plan.targets[1],
        healer=who or plan.order[i],next=successor or plan.order[i%#plan.order+1]}
    local lines={}
    for _,key in ipairs(M.formatKeys) do
        local format=plan.c[key]~="" and plan.c[key] or formatDefaults[key]
        local line=format:gsub("{(%a+)}",values)
        if received then line=line:gsub("%%T",values.tank) end
        lines[key:sub(4):lower()]=line
    end
    return lines
end
local function memberMacros(plan,position,received)
    local i=plan.lane and (position+1)//2 or position
    local successor=plan.lane and (plan.members[position+2] or plan.members[2-position%2])
    return macroText(plan,i,plan.members[position],successor,received)
end
local function checkFormats(plan)
    if not plan.custom then return true end
    for position in ipairs(plan.members) do
        local seen={}
        for _,line in pairs(memberMacros(plan,position,true)) do
            if #line>180 then return nil,"Shorten the format. A call exceeds 180 characters." end
            local key=line:lower()
            if seen[key] then return nil,"Use different text for each macro. Two calls match." end
            seen[key]=true
        end
    end
    return true
end

function M.defaults(player)
    local c={style=M.styles[1], interval=3, spell="Complete Heal", target="", order=player,
        preset="Even CCH", second="", lane=1, cast=10, recovery=2.5, recast=0, buffer=0,
        backup="", groups="", other="", gaps="", channel="Raid", follow=true, compact=false, internal=false, manual=""}
    for _,key in ipairs(M.formatKeys) do c[key]="" end
    return c
end

function M.joined(channel)
    return type(channel)=="string" and #channel<=65 and channel:match("^@([A-Za-z0-9_%-]+)$")
end

function M.parse(input,me)
    if type(input) ~= "table" or not contains(M.styles,input.style) or
        not (contains(M.channels,input.channel) or M.joined(input.channel)) then
        return nil, "Choose a style and channel."
    end
    local c = {style=input.style, channel=input.channel, interval=tonumber(input.interval),
        preset=input.preset, second=clean(input.second), lane=input.lane, cast=input.cast,
        recovery=input.recovery, recast=input.recast, buffer=input.buffer,
        compact=input.compact == true, follow=input.follow == true}
    for _, key in ipairs({"spell","target","order","backup","groups","other","gaps"}) do
        c[key] = clean(input[key])
        if #c[key] > 240 or c[key]:find("%c") then return nil, "Check " .. key .. " length and characters." end
    end
    if input.preset == "No downtime CCH" and c.style == "Timed CCH" then c.interval = 3 end
    if not c.interval or not (c.interval >= 0.5 and c.interval <= 60) then
        return nil, "Use an interval from 0.5 to 60 seconds."
    end
    c.interval = math.floor(c.interval*10 + 0.5)/10
    local chain = c.style == M.styles[1] or c.style == M.styles[2] or c.style == M.styles[3]
    local relay = c.style == "Call relay"
    local target = chain or c.style == "Fast tank"
    if input.internal~=nil and type(input.internal)~="boolean" then return nil,"Check the internal channel." end
    c.internal=chain and input.internal==true and (c.channel=="Raid" or c.channel=="Group" or M.joined(c.channel)~=nil)
    if c.internal then c.follow=true end
    c.manual=""
    if not chain then c.backup="" end
    if not target then c.target="" end
    if relay then c.spell="" end
    if target and not name(c.target) then return nil, "Enter the tank's character name." end
    if not relay and (#c.spell > 80 or not c.spell:match("^[%w][%w '%-%.:]+$")) then
        return nil, "Select a memorized heal or enter its exact name."
    end
    if not chain and (c.channel == "Tell next" or c.channel == M.hidden) then
        return nil, "Choose a group, raid, joined or silent channel."
    end
    if relay and c.channel == "Silent" then return nil, "A relay needs a chat channel." end
    local order, seen = {}, {}
    for who in c.order:gmatch("[^,%s]+") do
        if not name(who) or seen[who:lower()] then return nil, "Use each healer name once." end
        seen[who:lower()] = true
        order[#order+1] = who
    end
    if chain and #order < 2 then return nil, "Enter at least two healers in order." end
    if c.backup ~= "" and (not name(c.backup) or seen[c.backup:lower()]) then
        return nil, "Choose a backup outside the rotation."
    end
    c.order = table.concat(order,", ")
    if #c.order > 240 then return nil, "Use a shorter healer list." end
    local plan, why = M.presets.schedule(c,order,me)
    if not plan then return nil,why end
    -- The lane opener translates designated players' macros into ordered UCS calls.
    -- Keep the same flag list on both lanes, even when their local schedules differ.
    plan.manual={}
    if chain and input.manual~=nil and input.manual~="" then
        if type(input.manual)~="string" or #input.manual>240 or input.manual:find("%c") then
            return nil,"Check the manual healer list."
        end
        if not c.internal then return nil,"Manual healers need Hidden UCS and a visible channel." end
        local selected,ordered={},{}
        for who in input.manual:gmatch("[^,%s]+") do
            local key=who:lower()
            if not seen[key] or selected[key] then return nil,"Use each manual healer once and include them in the rotation." end
            selected[key]=true
        end
        for _,who in ipairs(order) do
            if selected[who:lower()] then
                plan.manual[who]=true
                ordered[#ordered+1]=who
            end
        end
        c.manual=table.concat(ordered,", ")
    end
    local openers={}
    for i,who in ipairs(order) do
        local lane=plan.lane and (2-i%2) or 1
        if not plan.manual[who] then openers[lane]=openers[lane] or who end
    end
    if chain and (not openers[1] or plan.lane and not openers[2]) then
        return nil,"Each lane needs a Lifeline healer to run the ready check."
    end
    plan.opener=openers[plan.lane or 1]
    local shared = table.concat({c.style,c.target,c.order,c.backup,tostring(c.interval),c.channel,
        table.concat(plan.gaps,","),c.preset,c.second,plan.lane or ""},"|"):lower()
    plan.c,plan.members,plan.chain,plan.relay,plan.timed = c,order,chain,relay,chain and not relay
    plan.aim = target and "tank" or c.style == "Group heal" and "group" or "current"
    local formats={}
    for i,key in ipairs(M.formatKeys) do
        local value,err=""
        if c.internal then value,err=parseFormat(key,input[key]) end
        if not value then return nil,key:sub(4).." macro. "..err end
        c[key],formats[i]=value,value
        if value~="" then plan.custom=true end
    end
    if c.internal then shared=shared.."|ucs|"..c.manual:lower() end
    if plan.custom then
        local valid,err=checkFormats(plan)
        if not valid then return nil,err end
        shared=shared.."|formats|"..table.concat(formats,"|")
    end
    plan.tag = M.tag(shared)
    return plan
end

-- A temporary adjustment never rewrites the saved plan or its player-authored buttons.
-- Shift every gap by the same number of milliseconds so paired lanes, uneven spacing
-- and the fractional boundaries of continuous chains keep their relative timing.
function M.adjusted(base,target,second,delay)
    if not base or not base.chain or not name(target) or (base.c.second~="" and
        (not name(second) or same(second,target))) or (base.c.second=="" and second~="") then
        return nil,"Choose distinct raid tanks."
    end
    if not math.tointeger(delay) or delay<500 or delay>60000 then return nil,"Use 0.5 to 60 seconds." end
    local delta=delay-ms(base.gaps[1])
    if not base.timed and delta~=0 then return nil,"A relay has no timer." end
    local plan={targets={},gaps={},offsets={}}
    for k,v in pairs(base) do if not plan[k] then plan[k]=v end end
    local elapsed=0
    for i,gap in ipairs(base.gaps) do
        local span=ms(gap)+delta
        if span<500 or span>60000 then return nil,"Every adjusted gap must stay within 0.5 to 60 seconds." end
        plan.targets[i]=second~="" and i%2==0 and second or target
        plan.gaps[i],plan.offsets[i]=span/1000,elapsed/1000
        elapsed=elapsed+span
    end
    local valid,err=checkFormats(plan)
    if not valid then return nil,err end
    plan.cycle=elapsed/1000
    if delta~=0 and base.c.preset=="No downtime CCH" then
        plan.warning="Live timing overrides the calculated no-downtime cycle."
    end
    return plan
end

function M.new(host, saved)
    local e = {visible=not host.loadWindow or host.loadWindow(), status={}, events={}, mode="Stopped", index=1, covering=false,
        me=host.me, preview=host.preview or false, revision=0}
    local p,base,slot,reserve,coordinated,route
    local probe,canTest,macros,macroRoute,manualLane,incoming,opener
    local manual,manualNames,manualSelf,baseManualLane
    local check,launched,votes
    local pending,lastSend,turn,revisions
    local statuses={"Ready","OOM","Break","Offline"}
    local serial,recent=0,{}
    local function note(message)
        e.message = message
        table.insert(e.events,1,message)
        if #e.events > 16 then table.remove(e.events) end
        return message
    end
    local function slotOf(who)
        for i,member in ipairs(p.order) do if same(member,who) then return i end end
    end
    local function participant(who)
        local i=slotOf(who)
        return i and p.order[i] or same(who,reserve) and reserve
    end
    local function needsCheck()
        return coordinated and not launched
    end
    -- A waiting display can receive a check without running a countdown.
    -- A private tell never reaches a reserve.
    local function waiting()
        if not p.chain or not p.c.follow or p.c.channel=="Silent" or e.covering then return end
        if coordinated and same(e.me,reserve) then return "Standby" end
        if slot and not opener and slot~=e.index then return "Ready" end
    end
    -- Temporary assignments belong to a single ready check and its pull.
    -- Copy on change so neither the saved plan nor the next check inherits them.
    local function watchFormats(active)
        if host.watchFormats then
            local listen=active and opener and p.custom and manualLane
            host.watchFormats(listen and p.c.channel or nil)
        end
    end
    local function resetRoles(checking)
        manual,manualNames,manualLane=p.manual,p.c.manual,baseManualLane
        manualSelf=slot and manual[p.order[slot]] or false
        macros,incoming=nil,nil
        watchFormats(checking)
    end
    local function assignManual(who)
        if manual[who] then return end
        local names,new={},{}
        for _,member in ipairs(p.members) do
            if member==who or manual[member] then
                new[member]=true
                names[#names+1]=member
            end
        end
        manual,manualNames,manualLane=new,table.concat(names,", "),true
        macros,incoming=nil,nil
        watchFormats(true)
        if same(e.me,who) then
            manualSelf=true
            if check then
                check.manualSelf=true
                if check.response~="Not ready" then check.response="Manual" end
            end
            local message=note("Use manual calls in "..p.c.channel.." for this pull. See Assignments.")
            if host.notify then host.notify(message) end
        end
    end
    local function reset(arm)
        if p then resetRoles() end
        if launched then e.status={} end
        pending,lastSend,turn,revisions=nil,nil,0,{}
        probe,incoming=nil,nil
        e.index, e.mode, e.covering = 1, "Stopped", false
        check,launched=nil,nil
        e.resumeMode,e.unavailable=nil,nil
        if arm and p then e.mode=waiting() or "Stopped" end
        e.lastCall,e.lastCallTime=nil,nil
        e.warned=false
        e.left = p and ms(p.gaps[#p.order] or p.c.interval) or 0
        e.duration = e.left
    end
    local function apply(plan)
        p,base = plan,plan
        e.config = p.c
        route=p.c.internal and M.hidden or p.c.channel
        baseManualLane=false
        slot=slotOf(e.me)
        opener=same(e.me,p.opener)
        reserve=p.c.backup~="" and (not p.lane or p.lane==p.c.lane) and p.c.backup or nil
        coordinated=p.chain and p.c.follow and p.c.channel~="Silent" and p.c.channel~="Tell next"
            and (slot~=nil or same(reserve,e.me)==true)
        local clients=reserve and 1 or 0
        for _,who in ipairs(p.order) do
            if p.manual[who] then baseManualLane=true else clients=clients+1 end
        end
        canTest=coordinated and route==M.hidden and clients>1 and M.comms~=nil
        e.status = {}
        e.revision = e.revision + 1
        reset(true)
    end
    function e.applyLive(target,second,delay)
        local adjusted,why=M.adjusted(base,target,second,delay)
        if not adjusted then return false,why end
        if adjusted.cycle~=p.cycle or adjusted.targets[1]~=p.targets[1] or adjusted.targets[2]~=p.targets[2] then
            pending,lastSend,probe,macros,incoming=nil,nil,nil,nil,nil
            if check then
                reset(true)
                note("Tank or delay changed. Start a fresh ready check.")
            end
        end
        p=adjusted
        if e.mode=="Stopped" or e.mode=="Ready" or e.mode=="Standby" then
            e.left=ms(p.gaps[(e.index-2)%#p.order+1])
            e.duration=e.left
        end
        return true
    end
    function e.clearLive()
        if p and p~=base then
            local changed=p.cycle~=base.cycle or p.targets[1]~=base.targets[1] or p.targets[2]~=base.targets[2]
            p=base
            if changed then reset() note("Live changes ended. Saved plan restored. Review before restarting.") end
        end
    end
    e.note=note
    local initial = M.parse(saved,host.me)
    if initial then
        apply(initial)
        note(e.mode=="Ready" and "Listening for "..p.opener.."." or
            e.mode=="Standby" and "On standby. Waiting for Cover." or "Plan loaded. Start when ready.")
    else
        e.config = M.defaults(host.me)
        e.config.internal=true
        note("Set a tank and rotation, or choose a direct healing style.")
    end

    local function scheduled() return p.chain and p.order[e.index] or e.me end
    local function tank(index) return p.targets[index or e.index] or p.c.target end
    local function active() return e.covering and p.c.backup or scheduled() end
    local function nextName(index) return p.chain and p.order[(index or e.index) % #p.order + 1] or "" end
    local function ready(who) return not e.status[who] or e.status[who] == "Ready" end
    local function blocked() return not ready(active()) end
    local function announceTurn()
        if e.alert and same(active(),e.me) and not blocked() then
            e.alert(e.covering and "cover" or "turn",tank())
        end
    end
    local function run()
        e.mode = "Running"
        e.deadline = host.now() + e.left
    end
    local function beginTurn()
        e.resumeMode,e.unavailable=nil,nil
        if manualSelf then
            e.mode="Manual"
        elseif not e.covering and coordinated and same(e.me,reserve) then
            e.mode="Standby"
        elseif blocked() then
            e.mode,e.unavailable="Paused",true
            note(active() .. " is unavailable. Cover or skip.")
        else
            if p.timed then run() else e.mode="Listening" end
            announceTurn()
        end
    end
    function e.tick()
        if check then
            check.left=math.ceil((check.expires-host.now())/1000)
            if check.left<=0 then
                check=nil
                resetRoles()
                note("Ready check expired. The opener can start a new check.")
            end
        end
        if pending then
            pending.left=math.ceil((pending.expires-host.now())/1000)
            if pending.left<=0 then
                pending=nil
                note("Cover expired. "..scheduled().." still has the turn.")
            end
        end
        if e.mode == "Running" then
            e.left = math.max(0, e.deadline - host.now())
            if e.left == 0 then
                e.mode = "Missed"
                note(active() .. " missed the call. Cast late, cover or skip.")
                if e.alert then e.alert("missed",active()) end
            elseif e.left<=1000 and e.duration>1000 and not e.warned then
                e.warned=true
                if e.alert and same(active(),e.me) and not blocked() then e.alert("due",tank()) end
            end
        end
    end
    local function advance()
        if not p.chain then return end
        turn,pending,lastSend,incoming=turn+1,nil,nil,nil
        e.index, e.covering, e.left = e.index % #p.order + 1, false, ms(p.gaps[e.index])
        e.warned=false
        e.duration = e.left
        if e.unavailable or (e.mode~="Stopped" and e.mode~="Paused") then beginTurn()
        elseif e.mode=="Paused" then e.resumeMode=nil end
    end

    local function cover()
        e.covering,pending,incoming=true,nil,nil
        if launched and e.alert and not same(e.me,reserve) then e.alert("confirmed",reserve) end
        note(active().." covers "..scheduled().." for this turn.")
        if same(active(),e.me) and not e.visible and host.notify then
            host.notify("COVER NOW. Heal "..tank().." for "..scheduled()..". Open /lifeline.")
        end
        -- A replacement may take over after a miss. Give the substitute
        -- the covered slot's full preparation interval, never a zero timer.
        e.left=ms(p.gaps[(e.index-2)%#p.order+1])
        e.duration,e.warned=e.left,false
        beginTurn()
    end

    local function tag()
        local scope=route==M.hidden and host.ucsScope and "|"..host.ucsScope or ""
        return M.tag(p.tag .. "|" .. e.me .. "|" .. p.c.spell .. scope)
    end
    local function callText(kind,index,legacySender)
        index=index or e.index
        local dest = p.aim == "tank" and tank(index) or p.aim == "group" and "group" or "current target"
        if kind=="heal" and p.relay then kind="relay" end
        local suffix = ""
        if p.chain and kind ~= "sos" then
            local fmt = ms(p.gaps[index])%100~=0 and " in %.3fs" or " in %.1fs"
            suffix = " - " .. nextName(index) .. " next" .. (p.timed and fmt:format(p.gaps[index]) or "")
        end
        -- Only accept the original 0.4.0 format with its exact plan tag and speaker.
        if legacySender then
            return "[LL "..p.tag.."] "..legacySender.." "..oldCalls[kind]..dest..suffix
        end
        return M.calls[kind]..dest..suffix
    end
    local function chat(kind,index,body)
        local channel=p.c.channel
        if channel=="Silent" then return end
        body=body or callText(kind,index)
        if channel==M.hidden then return M.hidden.."  /  "..(host.ucsAudience or "").."  /  "..body end
        local prefix=channel=="Raid" and "/rsay" or channel=="Group" and "/gsay" or "/tell "..nextName(index)
        if M.joined(channel) then
            -- Previews can show a logical name before the player joins. Only a resolved /n may be sent.
            prefix=(host.resolve and host.resolve(channel)) or channel
        end
        return prefix.." "..body
    end
    local function matchCall(body,sender,kind,index,mirror)
        local expected=callText(kind,index)
        if route==M.hidden or mirror then
            if same(body,"C1 "..p.tag.." "..expected) then return expected end
            return
        end
        if same(body,expected) or (body:sub(1,1)=="[" and same(body,callText(kind,index,sender))) then
            return expected
        end
    end

    -- Check the active lane, including live adjustments. A player's choice of
    -- spell is private and deliberately absent from the shared plan code.
    local function scope()
        return M.tag(table.concat({p.c.internal and "v3" or "v2",p.tag,tank(1):lower(),tank(2):lower(),ms(p.gaps[1])},"|"))
    end
    local function stamp(id)
        return M.tag(id.."|"..scope())
    end
    local function handoff(kind,index,id,number)
        local body=callText(kind,index)
        if id then return body.." ["..stamp(id).."-"..number.."]" end
        return body
    end
    local function sequence()
        -- A restart can happen within the same clock tick. This distinguishes
        -- requests, it does not authenticate the chat sender.
        serial=serial+1
        return M.tag(table.concat({host.now(),host.epoch and host.epoch() or os.time(),
            math.random(0,2147483647),serial},"|"))
    end
    local function duplicate(sender,id)
        local key=sender:lower().."|"..id
        if contains(recent,key) then return true end
        table.insert(recent,key)
        if #recent>32 then table.remove(recent,1) end
        return false
    end
    local function available(channel)
        return host.present() and (not host.canSend or host.canSend(channel)) and
            (not M.joined(channel) or (host.resolve and host.resolve(channel)))
    end
    local function visible(body)
        if not available(p.c.channel) then return false end
        local line=chat(nil,nil,body)
        return line and line:sub(1,1)=="/" and host.send(line)~=false
    end
    local function internal(body)
        return available(M.hidden) and host.sendUcs and host.sendUcs("C1 "..p.tag.." "..body)
    end
    local function dispatch(body,index,reply,mirror,announcement)
        local channel=p.c.channel
        if route==M.hidden then
            if not internal(body) then return false end
            -- A public notification is informational. Never publish a failed UCS payload.
            if p.c.internal and announcement and not visible(announcement) then
                if host.notify then host.notify("Hidden UCS sent. Visible call failed. Check "..channel..".") end
                return true,false,true
            end
            return true
        end
        local line=reply and "/tell "..p.opener.." "..body or chat(nil,index,body)
        if line and (line:sub(1,1)~="/" or host.send(line)==false) then return false end
        if mirror and e.mirror and (channel=="Raid" or M.joined(channel)) then
            return true,e.mirror("C1 "..p.tag.." "..body)==false
        end
        return true
    end
    local function sendCheck(body,reply,mirror,announcement)
        if not available(route) then
            note(route==M.hidden and "Hidden UCS unavailable. Check Sync and the selected room."
                or "Call channel unavailable. Check your group, raid or room.")
            return false
        end
        if dispatch(body,nil,reply,mirror,announcement) then return true end
        note("Message failed. Check the channel and try again.")
        return false
    end
    local function comms()
        if not probe then
            probe=M.comms(host,p,reserve,scope(),note,internal,visible,duplicate)
        end
        return probe
    end
    function e.pulseComms()
        if probe then probe.pulse() end
    end
    local function checkText(kind,id,answer,number)
        if kind=="reply" then return M.calls.reply.."for "..p.opener.." - "..answer.." #"..number.." ["..id.."]" end
        return M.calls[kind].."on "..tank(1).." ["..id.."]"
    end
    local function newCheck(id,owner)
        resetRoles(true)
        probe=nil
        votes={}
        local c={id=id,opener=p.opener,owner=owner,count=1,total=#p.order+(reserve and 1 or 0),
            complete=false,expires=host.now()+60000,left=60}
        if owner then
            c.replies,c.canManual={},{}
            for _,who in ipairs(p.order) do
                c.replies[who]=who==p.opener and "Ready" or manual[who] and "Manual" or "Waiting"
                if p.c.internal and c.replies[who]=="Waiting" then c.canManual[who]=true end
            end
            if reserve then c.replies[reserve]="Waiting" end
        end
        check=c
    end
    local function ask()
        if not ready(p.opener) then return note("Set yourself Ready before starting.") end
        local id=scope().."-"..sequence()
        local message=baseManualLane and "Ready check on "..tank(1).." - manual healers, use your ready macro." or nil
        if not sendCheck(checkText("check",id),false,false,message) then return end
        newCheck(id,true)
        note("Ready check sent. Waiting for replies.")
    end
    local function reply(id,answer)
        if not check or check.owner or id~=check.id or (answer~="Ready" and answer~="Not ready") then return end
        if manualSelf and answer=="Ready" then return end
        if answer=="Ready" and not ready(slot and p.order[slot] or reserve) then
            return note("Change your status to Ready first.")
        end
        local number=(votes[e.me] or 0)+1
        if not sendCheck(checkText("reply",id,answer,number),true) then
            if answer=="Not ready" and check.response=="Ready" then
                check.response=nil
                local warning=note("Could not withdraw readiness. Tell "..check.opener.." before the pull.")
                if host.notify then host.notify(warning) end
            end
            return
        end
        votes[e.me]=number
        check.response=answer
        note(answer.." sent to "..check.opener..".")
    end
    local function withdraw()
        if check and not check.owner and check.response=="Ready" then
            reply(check.id,"Not ready")
        end
    end
    local function confirm(id)
        launched,check=id,nil
        if manualSelf then e.mode="Manual" end
        -- Personal annotations from before the check never override the confirmed roster.
        e.status={}
    end
    local function canLaunch(id)
        return check and id==check.id and check.owner and check.complete and ready(p.opener)
    end
    local function launch(id)
        if not canLaunch(id) then return end
        local body=checkText("begin",id)
        local first=manual[scheduled()] and "Chain started - "..scheduled().." first on "..tank().."." or nil
        if first and not available(p.c.channel) then return note("Check the visible channel before calling "..scheduled()..".") end
        if not sendCheck(body,false,false,first) then return end
        confirm(id)
        lastSend={id=id,body=body,announcement=first}
        note(manual[scheduled()] and "Chain started. Waiting for "..scheduled().."'s macro."
            or p.relay and "Chain started. Press Call next after healing." or "Countdown started. Press Cast heal when ready.")
        beginTurn()
    end
    local function recordVote(who,answer)
        if check.replies[who]==answer then return end
        if check.replies[who]=="Ready" then check.count=check.count-1 end
        check.replies[who]=answer
        check.canManual[who]=nil
        if answer=="Ready" then check.count=check.count+1 end
        check.complete=check.count==check.total
        if answer=="Not ready" and e.alert then e.alert("declined",who) end
        local complete=p.timed and not manual[p.order[1]] and "Everyone is ready. Choose Start & Cast or Start chain."
            or "Everyone is ready. Press Start chain."
        note(check.complete and complete or who.." / "..answer)
    end
    local function assignment(i,id)
        return "Manual slot "..i.." ["..id.."]"
    end
    local function useManual(id,who)
        if not check or not check.owner or check.id~=id or not check.canManual[who] or
            check.replies[who]~="Waiting" then return end
        local i=slotOf(who)
        if not available(p.c.channel) then return note("Check the visible channel before switching "..who..".") end
        if not sendCheck(assignment(i,id)) then return end
        assignManual(who)
        recordVote(who,"Manual")
        local invite=who..", use manual calls for slot "..i.." on "..tank(i).."."
        local readyText=macroText(p,i,nil,nil,true).ready
        if #invite+#readyText+10<=180 then invite=invite.." Reply: "..readyText end
        if not visible(invite) then return note("Manual assigned. Visible notice failed. Tell "..who.." directly.") end
        note(who.." will use manual calls. Wait for a reply before confirming.")
    end
    local function receiveAssignment(sender,body)
        if not check or check.owner or not same(sender,p.opener) then return end
        local i=tonumber(body:match("^Manual slot (%d+) "))
        local who=i and p.order[i]
        if who and who~=p.opener and body==assignment(i,check.id) then assignManual(who) end
    end
    local function receiveCheck(sender,channel,body,wrongPlan)
        if slot and p.manual[p.order[slot]] then return end
        if route==M.hidden and channel~=M.hidden then return end
        local code,n=body:match(" %[(%x+)%-(%x+)%]$")
        if not code or #code~=8 or #n~=8 then return end
        if wrongPlan or code:lower()~=scope() then
            if same(sender,p.opener) and same(channel,route) and e.mode~="Stopped" and
                body:match("^Ready check on [A-Za-z]+ %[%x+%-%x+%]$") and not duplicate(sender,code..n) then
                local warning=note("Plan mismatch with "..sender..". Check version, order, tank, backup and timing.")
                if host.notify then host.notify(warning) end
            end
            return
        end
        local id=code:lower().."-"..n:lower()
        if check and check.owner then
            if check.id~=id or channel~=(route==M.hidden and M.hidden or "Tell next") then return end
            local i=slotOf(sender)
            local who=i and p.order[i] or same(sender,reserve) and reserve
            if not who or who==p.opener or p.manual[who] then return end
            local number=tonumber(body:match(" #(%d%d?%d?%d?) %[")) or 0
            if number<=(votes[who] or 0) then return end
            for _,answer in ipairs({"Ready","Not ready"}) do
                if same(body,checkText("reply",id,answer,number)) then
                    if manual[who] and answer=="Ready" then return end
                    votes[who]=number
                    return recordVote(who,answer)
                end
            end
        elseif same(sender,p.opener) and same(channel,route) and e.mode~="Stopped" and e.mode~="Paused" then
            if same(body,checkText("check",id)) then
                if duplicate(sender,id) then return end
                reset(true)
                newCheck(id,false)
                local message=note(sender.." asks if you are ready for "..tank()..".")
                if host.notify then host.notify(message.." Answer in Lifeline.") end
                if e.alert then e.alert("check",sender) end
            elseif check and check.id==id and (check.response=="Ready" or check.response=="Manual")
                and same(body,checkText("begin",id)) then
                confirm(id)
                note(manualSelf and "Chain started. Use your visible macros." or e.mode=="Standby" and "Ready confirmed. On standby for Cover."
                    or "Ready confirmed. Waiting for "..sender.." to call.")
            end
        end
    end
    -- Only one outstanding offer for this slot. Replies carry its exact pull, turn and nonce.
    local function coverText(action,id)
        local detail
        if action=="cover" then detail="request - "..reserve..", heal "..tank().." for "..scheduled()
        elseif action=="acceptCover" then detail="accepted by "..reserve
        elseif action=="declineCover" then detail="declined by "..reserve
        else detail="cancelled for "..scheduled() end
        return M.calls.cover..detail..(id and " ["..id.."]" or "")
    end
    local function canCancel(who,by)
        return same(who,by) or same(who,p.opener) or same(who,scheduled())
    end
    local function requestCover(by,id)
        local mine=same(e.me,reserve)
        pending={by=by,id=id,mine=mine,canCancel=canCancel(e.me,by),left=10,expires=host.now()+10000}
        local message=note(by.." asked "..reserve.." to cover "..scheduled().." on "..tank()..". Awaiting reply.")
        if mine then
            if e.alert then e.alert("requested",scheduled()) end
            if host.notify and not e.visible then host.notify(message.." Answer in /lifeline.") end
        end
    end
    local function answerCover(action,who,id,remote)
        if not pending or pending.id~=id then return end
        if action=="cancelCover" then
            if not canCancel(who,pending.by) then return end
        elseif not same(who,reserve) then return end
        if action=="acceptCover" and not remote and not ready(reserve) then
            return note("Set yourself Ready before accepting cover.")
        end
        if not remote and not sendCheck(coverText(action,id),false,true,coverText(action)) then return end
        pending=nil
        if action=="acceptCover" then return cover() end
        note(who..(action=="declineCover" and " declined" or " cancelled").." cover. "..scheduled().." still has the turn.")
    end
    local function receiveCover(sender,body)
        if not reserve or e.covering then return end
        if pending then
            for _,action in ipairs({"acceptCover","declineCover","cancelCover"}) do
                if same(body,coverText(action,pending.id)) then return answerCover(action,sender,pending.id,true) end
            end
        end
        local nonce=body:match("-(%x+)%]$")
        if not slotOf(sender) or not nonce or #nonce~=8 then return end
        -- The opener can need cover before the first handoff. A ready listener who missed
        -- Start chain can verify that opening request against the same check and slot.
        local pull=launched or check and check.response=="Ready" and same(sender,p.opener) and check.id
        if not pull then return end
        local id=stamp(pull).."-"..turn.."-"..nonce
        if same(body,coverText("cover",id)) and not duplicate(sender,id) and not pending then
            if not launched then confirm(pull) end
            requestCover(sender,id)
        end
    end
    local function changeStatus(who,value)
        e.status[who]=value
        if blocked() and (e.mode=="Running" or e.mode=="Listening") then
            e.mode,e.unavailable="Paused",true
        elseif e.unavailable and not blocked() then
            beginTurn()
        end
        note(who.." / "..value)
    end
    local function statusText(value,number)
        return M.calls.status..value.." ["..stamp(launched).."-"..number.."]"
    end
    local function receiveStatus(sender,body)
        local who=participant(sender)
        local number=tonumber(body:match("%-(%d+)%]$"))
        if not who or not number or number>999999 or number<=(revisions[who] or 0) then return end
        for _,value in ipairs(statuses) do
            if same(body,statusText(value,number)) then
                revisions[who]=number
                return changeStatus(who,value)
            end
        end
    end

    -- A matching handoff proves the start to a ready player who missed it. Accept forward
    -- corrections within a single lap, never a second copy or a call from an earlier pull.
    local function receiveHandoff(sender,body)
        local id=launched or check and (check.response=="Ready" or check.response=="Manual") and check.id
        if not id then return end
        local number=tonumber(body:match("%-(%d+)%]$"))
        if not number or number<turn or number>=turn+#p.order then return end
        local index=number%#p.order+1
        local who=p.order[index]
        local prefix="Manual "..index.." "
        local translated=p.c.internal and who~=p.opener and same(sender,p.opener) and body:sub(1,#prefix)==prefix
        if number==turn and e.covering then
            if not same(sender,reserve) then return end
        elseif translated then
            sender,body=who,body:sub(#prefix+1)
        elseif manual[who] or not same(sender,who) then return end
        if not same(body,handoff("heal",index,id,number)) and not same(body,handoff("skip",index,id,number)) then return end
        -- An ordered handoff from the opener can recover a lost assignment frame.
        if translated then assignManual(who) end
        local recovered=number~=turn or not launched
        if not launched then confirm(id) end
        turn,e.index=number,index
        note((recovered and "Synced. " or "")..sender.." called "..nextName()..".")
        advance()
    end

    -- Only the lane opener translates a designated player's public macro.
    -- The two-line social passes the turn on its second line.
    local function macroList()
        local prefix=chat(nil,nil,"")
        if not macros or macroRoute~=prefix then
            macros,macroRoute={},prefix
            -- A coordinator can prepare both lanes, even when listening to only one.
            for position,who in ipairs(p.members) do
                if manual[who] then
                    local lines=memberMacros(p,position)
                    for k,line in pairs(lines) do lines[k]=prefix..line end
                    macros[who]=lines
                end
            end
        end
        return macros
    end
    local function receiveMacro(sender,body)
        if not opener or not manualLane or #body>180 or body:find("%c") then return end
        local i=slotOf(sender)
        local who=i and p.order[i]
        e.tick()
        if not who or not manual[who] then return end
        body=clean(body):gsub(" +"," ")
        local m=macroText(p,i,nil,nil,true)
        if check and check.owner then
            if same(body,m.ready) then recordVote(who,"Ready")
            elseif same(body,m.decline) then recordVote(who,"Not ready") end
            return
        end
        if not launched or e.covering or i~=e.index or e.mode=="Paused" or e.mode=="Stopped" then return end
        local kind
        if same(body,m.heal) then kind="heal"
        elseif same(body,m.skip) then kind="skip"
        elseif same(body,m.incoming) then
            incoming=host.now()+15000
            return note(who.." called a heal on "..tank()..". Waiting for the cue to "..nextName()..".")
        elseif incoming and host.now()<incoming and same(body,m.next) then kind="heal"
        else
            -- An intervening line from this healer can be a correction to a wrong tank.
            incoming=nil
            return
        end
        local line="Manual "..i.." "..handoff(kind,i,launched,turn)
        local sent=internal(line)
        advance()
        lastSend={id=launched.."-"..turn,body=line}
        note(sent and who.." called "..active().." by macro." or "Macro received. UCS failed. Use Resend call.")
    end

    -- Wider client chat events for custom text can only reach the manual interpreter.
    function e.receiveCustom(sender,channel,body)
        if p and p.custom and opener and manualLane and (check or launched) and name(sender)
            and type(body)=="string" and same(channel,p.c.channel) then
            return receiveMacro(sender,body)
        end
    end

    function e.receive(sender, channel, body, mirror)
        if not name(sender) or type(body)~="string" or type(channel)~="string" then return end
        if not p or not p.chain or not p.c.follow or channel=="Silent" or same(sender,e.me) then return end
        if not mirror and canTest and not launched and not check and e.mode~="Paused" and
            (e.mode~="Stopped" or opener) and #body<=180 then
            if channel==M.hidden and body:find("C1 "..p.tag.." Comms ",1,true)==1 then
                return comms().receive(sender,body:sub(13),false)
            elseif p.c.internal and same(channel,p.c.channel) and body:sub(1,#M.calls.test)==M.calls.test then
                return comms().receive(sender,body,true)
            end
        end
        if p.c.internal then
            if mirror then return end
            if same(channel,p.c.channel) then return receiveMacro(sender,body) end
            if channel~=M.hidden then return end
            local who=participant(sender)
            if manual[who] and not (check and check.owner and not p.manual[who]
                and body:sub(13,24)=="Ready reply ") then return end
        end
        if coordinated and body:sub(-1)=="]" then
            e.tick()
            if #body>180 then return end
            if route==M.hidden or mirror then
                if not same(body:sub(1,12),"C1 "..p.tag.." ") then
                    if not mirror and body:match("^C1 %x%x%x%x%x%x%x%x Ready check ") then
                        receiveCheck(sender,channel,body:sub(13),true)
                    end
                    return
                end
                body=body:sub(13)
            end
            if p.c.internal and body:sub(1,12)=="Manual slot " then return receiveAssignment(sender,body) end
            if not mirror and (body:sub(1,6)=="Ready " or body:sub(1,6)=="Chain ") then
                return receiveCheck(sender,channel,body)
            end
        end
        if (mirror and not (p.c.channel=="Raid" or M.joined(p.c.channel)))
            or (not mirror and not same(channel,route)) or e.mode=="Stopped" then return end
        if e.mode=="Paused" and not e.unavailable then return end
        if coordinated and body:sub(-1)=="]" then
            if body:sub(1,#M.calls.cover)==M.calls.cover then return receiveCover(sender,body) end
            if launched and body:sub(1,#M.calls.status)==M.calls.status then return receiveStatus(sender,body) end
            return receiveHandoff(sender,body)
        end
        if e.mode=="Paused" then return end
        -- Only a named member of this lane or its backup can signal an emergency.
        if e.alert and body:lower():find("extra heals needed on ",1,true) then
            local source=slotOf(sender)
            if source or same(sender,p.c.backup) then
                if matchCall(body,sender,"sos",source,mirror) then
                    local key=sender:lower().."|"..tank(source)
                    local now=host.now()
                    if e.lastSos~=key or now-e.lastSosTime>=900 then
                        e.lastSos,e.lastSosTime=key,now
                        e.alert("sos",tank(source))
                    end
                end
            end
            return
        end
        if coordinated then return end
        local index = e.index
        if channel == "Tell next" then
            -- Private tells omit all intervening turns. Only my predecessor can cue me.
            if not e.covering then
                for i,who in ipairs(p.order) do
                    if same(who,sender) then index=i break end
                end
            end
            if not same(e.covering and active() or p.order[index],sender)
                or not same(nextName(index),e.me) then return end
        elseif not same(sender,active()) then return end
        for _, kind in ipairs({"heal","skip"}) do
            local expected=matchCall(body,sender,kind,index,mirror)
            if expected then
                local key=sender:lower().."|"..expected
                local now=host.now()
                if e.lastCall == key and now - e.lastCallTime < 900 then return end
                e.lastCall, e.lastCallTime = key,now
                e.index=index
                note(sender .. " called " .. nextName() .. ".")
                advance()
                return
            end
        end
    end

    function e.snapshot()
        e.tick()
        local lookup=host.lookup and host.lookup(e.config.channel)
        if not e.visible then return {visible=false,lookup=lookup,ucsAudience=host.ucsAudience} end
        local s = {visible=true, me=e.me, preview=e.preview, styles=M.styles, channels=M.channels,
            ucs=host.ucsStatus and host.ucsStatus() or "unsupported", ucsEnabled=host.ucsEnabled==true,
            ucsMode=host.ucsMode, ucsAudience=host.ucsAudience,
            ucsCustom=host.ucsCustom, ucsLeader=host.ucsLeader, ucsScope=host.ucsScope, ucsIssue=host.ucsIssue,
            config=e.config, formatDefaults=formatDefaults, revision=e.revision, message=e.message, events=e.events, configured=p ~= nil,
            mode=e.mode, left=e.left, status=e.status, covering=e.covering, roster=e.roster or {},
            gems=e.gems or {}, current=e.current or "", zone=e.zone, compact=e.config.compact,
            presets=M.presets.names, inbox=e.inbox, presetInbox=e.presetInbox,
            liveActive=e.liveActive,liveObserver=e.liveObserver,liveInvite=e.liveInvite,
            openSync=e.openSync, openAlerts=e.openAlerts, lookup=lookup}
        if p then
            s.tank,s.targets,s.lane,s.warning=tank(),p.targets,p.lane,p.warning
            s.order,s.active,s.next,s.scheduled = p.order,active(),nextName(),scheduled()
            s.chain,s.timed,s.relay,s.aim,s.blocked = p.chain,p.timed,p.relay,p.aim,blocked()
            s.canWait=waiting()~=nil
            s.opener,s.manual,s.manualSelf,s.manualNames=p.opener,manual,manualSelf,manualNames
            s.canStartCast=p.timed and not manual[p.order[1]]
            if manualNames~="" then s.macros=macroList() end
            s.canTest=canTest and opener and needsCheck() and not check or false
            s.comms=probe and probe.view()
            s.sharedCover=coordinated and reserve~=nil
            s.sharedStatus=launched~=nil
            s.statusName=slot and p.order[slot] or reserve
            s.pendingCover=pending
            s.canResend=lastSend~=nil
            s.resendId=lastSend and lastSend.id
            s.needsCheck,s.check=needsCheck(),check
            s.gaps,s.offsets,s.cycle = p.gaps,p.offsets,p.cycle
            s.duration = e.duration
            s.turn,s.token,s.tag = not manualSelf and same(e.me,s.active),tag(),p.tag
        end
        return s
    end

    -- Use the same lane selection, target rules and rounded offsets for a draft as for play.
    function e.schedule(c)
        local plan,why=M.parse(c,e.me)
        if not plan then return {error=why} end
        local formats
        if plan.c.internal then
            local sample=2
            for position,who in ipairs(plan.members) do
                if plan.manual[who] then sample=position break end
            end
            formats=memberMacros(plan,sample)
        end
        return {gap=plan.gaps[1],cycle=plan.cycle,count=#plan.order,lane=plan.lane,formats=formats,
            order=plan.order,offsets=plan.offsets,targets=plan.targets,warning=plan.warning}
    end

    local function mySlot()
        if p.chain then return slot end
    end
    function e.draft(kind)
        if not p or manualSelf or (kind ~= "heal" and kind ~= "skip" and kind ~= "sos") then return end
        if kind == "skip" and not p.chain or kind == "sos" and p.c.channel == "Silent" then return end
        local index=mySlot()
        if p.chain and kind ~= "sos" and not index and not same(p.c.backup,e.me) then return end
        local label = kind == "skip" and "Skip" or kind == "sos" and "SOS" or p.relay and "Call" or "Heal"
        local effect = ""
        if kind == "heal" and not p.relay then
            effect = p.aim == "tank" and "Target PC " .. tank(index) or
                p.aim == "group" and "Keep target" or "Check current PC target"
            effect = effect .. "  /  Cast " .. p.c.spell
        end
        local subject = same(p.c.backup,e.me) and "Cover" or p.aim == "tank" and tank(index) or p.c.style
        local preview
        if launched and not p.c.internal and kind~="sos" and same(active(),e.me) then preview=handoff(kind,e.index,launched,turn) end
        return {label=("LL " .. label .. " " .. subject):sub(1,15),
            line="/lifeline " .. kind .. " " .. tag(), effect=effect, chat=chat(kind,index,preview) or "",
            token=tag()}
    end

    -- The only route to host.cast is a button activation or a matching player command.
    local function press(kind, token, opening, offer)
        if not p or token ~= tag() then return note("Plan changed. Review the hotbutton again.") end
        if offer and (not launched or not p.timed or not pending or not pending.mine
            or pending.id~=offer or not ready(reserve) or e.mode=="Paused") then
            return note("Check the cover request and your Ready status.")
        end
        if kind~="sos" and needsCheck() and not opening then return note("Wait for the opener to complete the ready check.") end
        if not e.draft(kind) then return note("Action is unavailable for this plan.") end
        if kind ~= "sos" and not offer then
            if not same(active(),e.me) then return note("Waiting for " .. active() .. ". Use Mark called to resync.") end
            if kind == "heal" and blocked() then return note("Unavailable. Set Ready or skip.") end
        end
        if not host.present() then return note("No active character in this zone.") end
        if M.joined(p.c.channel) and not (host.resolve and host.resolve(p.c.channel)) then
            return note("Cannot verify "..p.c.channel..". Check /list before pressing again.")
        end
        local hidden=route==M.hidden
        if hidden and not (host.ucsStatus and host.ucsStatus()=="ready" and host.sendUcs and available(M.hidden)) then
            return note("Hidden UCS unavailable. Check Sync or change the call channel.")
        end
        if host.canSend and not host.canSend(p.c.channel) then
            return note("Channel unavailable. Join the raid or group, or change channels.")
        end
        if kind == "heal" and not p.relay then
            -- Confirm the target and gem before committing the backup to this turn.
            -- A failed acceptance leaves the original healer in place and cancels the cast.
            local function accept()
                e.tick()
                if not pending or pending.id~=offer then return false,"Cover expired. No cast requested." end
                answerCover("acceptCover",e.me,offer)
                return e.covering,e.message
            end
            local ok, why = host.cast(p.c.spell,p.aim,tank(),offer and accept or nil)
            if not ok then return note(why) end
        end
        if opening then
            confirm(opening)
            e.mode="Running"
        end
        local index=kind=="sos" and mySlot() or e.index
        local body=kind=="sos" and callText(kind,index) or handoff(kind,index,launched,turn)
        local announcement=p.c.internal and callText(kind,index) or nil
        local sent,missedMirror,missedVisible=dispatch(body,index,false,p.chain,announcement)
        if not sent and (kind~="heal" or p.relay) then
            return note(hidden and "UCS call failed. Check Sync before trying again." or "Channel unavailable. Check chat.")
        end
        note(kind=="sos" and "Emergency call requested." or kind=="skip" and "Turn skipped." or
            p.relay and "Next call requested." or "Cast requested for "..p.c.spell..".")
        if kind~="sos" then
            -- A successful spell request consumes this slot even when its announcement failed.
            advance()
            if launched then lastSend={id=launched.."-"..turn,body=body,mirror=true,announcement=announcement} end
        end
        if not sent then
            return note(lastSend and "Cast requested. Call failed. Use Resend call or tell the next healer." or
                "Cast requested. Call failed. Tell the next healer manually.")
        end
        if missedVisible then return note("UCS sent. Visible call failed. Check "..p.c.channel..".") end
        if missedMirror then note("Visible call requested. Quiet copy failed. Check the next turn.") end
    end

    local function setVisible(visible)
        if e.visible == visible then return end
        e.visible = visible
        if host.saveWindow and not host.saveWindow(visible) then
            note("Could not save window visibility. This change applies to this session only.")
        end
    end

    function e.act(action, value, extra)
        e.tick()
        if action == "toggle" then setVisible(not e.visible)
        elseif action == "sync" then
            setVisible(true)
            e.config.compact, e.openSync = false, (e.openSync or 0) + 1
        elseif action == "alerts" then
            setVisible(true)
            e.config.compact, e.openAlerts = false, (e.openAlerts or 0) + 1
        elseif action == "close" then setVisible(false)
        elseif action == "full" or action == "compact" then
            setVisible(true)
            e.config.compact = action == "compact" and p ~= nil
        elseif action == "save" then
            local plan, why = M.parse(value,e.me)
            if not plan then note(why) return false end
            if not host.save(plan.c) then note("Save failed. Previous plan kept.") return false end
            withdraw()
            if e.planChanged then e.planChanged() end
            apply(plan)
            note("Plan saved. Rotation reset.")
            return true
        elseif not p then return note("Configure a plan first.")
        elseif action == "heal" or action == "skip" or action == "sos" then return press(action,value)
        elseif action=="stop" or action=="reset" or action=="leaveZone" then
            if action~="leaveZone" then withdraw() end
            reset(action=="reset")
            note(action=="reset" and "Rotation reset." or "Rotation stopped.")
        elseif manualSelf and action~="reply" then return note("Use manual calls in "..p.c.channel..".")
        elseif action=="testComms" and canTest and opener and needsCheck() and not check and value==tag() then
            comms().start(sequence())
        elseif action=="sendTest" and probe then probe.join(value)
        elseif action=="closeTest" and probe then probe.close(value)
        elseif action=="useManual" then useManual(value,extra)
        elseif action=="manualReady" and check and check.owner and value==check.id and manual[extra]
            and (check.replies[extra]=="Manual" or check.replies[extra]=="Ready") then
            recordVote(extra,check.replies[extra]=="Ready" and "Manual" or "Ready")
        elseif action=="check" and check and check.owner and check.id==value then ask()
        elseif action=="reply" then reply(value,extra)
        elseif action=="begin" then launch(value)
        elseif action=="beginHeal" then
            if canLaunch(value) and p.timed and not manual[p.order[1]] then return press("heal",extra,value) end
        elseif action=="resend" and lastSend and value==lastSend.id then
            if sendCheck(lastSend.body,false,lastSend.mirror,lastSend.announcement) then note("Call resent. No spell requested.") end
        elseif action=="coverHeal" and pending and pending.mine and value==pending.id then
            return press("heal",extra,nil,value)
        elseif action=="acceptCover" or action=="declineCover" or action=="cancelCover" then
            return answerCover(action,e.me,value)
        elseif action == "run" and p.chain then
            if check then return end
            if needsCheck() and opener then return ask() end
            probe,incoming=nil,nil
            if e.mode=="Running" or e.mode=="Listening" or e.mode=="Ready" or e.mode=="Standby" then
                if pending then
                    pending=nil
                    note("Paused during a cover request. Check the current turn before resuming.")
                end
                e.resumeMode=e.mode
                e.mode = "Paused"
            elseif e.mode ~= "Missed" and not blocked() then
                local resume=e.resumeMode
                e.resumeMode,e.unavailable=nil,nil
                if resume=="Running" then run()
                elseif resume then e.mode=resume
                elseif e.mode=="Stopped" and waiting() then e.mode=waiting()
                else beginTurn() end
            end
        elseif needsCheck() and (action=="cover" or action=="mark" or action=="jump") then
            return note("Wait for the opener to complete the ready check.")
        elseif action == "mark" and p.chain then
            note("Marked " .. active() .. " called locally.")
            advance()
        elseif action == "jump" and p.chain and p.order[value] then
            incoming=nil
            if launched then
                turn=turn-turn%#p.order+value-1
                pending,lastSend,e.covering,e.unavailable,e.resumeMode=nil,nil,false,nil,nil
            else reset() end
            e.index = value
            e.left = ms(p.gaps[(value-2)%#p.order+1])
            e.duration = e.left
            note("Resynced to " .. active() .. ".")
            if launched then beginTurn() end
        elseif action == "cover" and p.chain then
            if not reserve or e.covering then return end
            if value and (value~=scheduled() or extra~=tank()) then
                return note("The turn or tank changed. Review before requesting cover.")
            end
            if not ready(p.c.backup) then return note(p.c.backup.." is unavailable.") end
            if coordinated and reserve then
                if not slot or pending or e.mode=="Paused" and not e.unavailable then return end
                local id=stamp(launched).."-"..turn.."-"..sequence()
                if sendCheck(coverText("cover",id),false,true,coverText("cover")) then requestCover(e.me,id) end
                return
            end
            cover()
        elseif action=="status" and (contains(p.order,value) or value==p.c.backup or value==e.me)
            and contains(statuses,extra) then
            if launched then
                if not same(e.me,value) then return end
                value=participant(e.me)
                local number=(revisions[value] or 0)+1
                if not sendCheck(statusText(extra,number),false,true) then return end
                revisions[value]=number
            elseif same(e.me,value) and extra~="Ready" then withdraw() end
            changeStatus(value,extra)
        end
    end
    return e
end

return M
