-- All time is monotonic milliseconds. Time and incoming calls can only move the display.
local M = {}
M.styles = {"Timed CCH", "Staggered CCH", "Call relay", "Fast tank", "Group heal", "Spot heal", "HoT", "Cure"}
M.hidden = "Hidden UCS"
function M.validRoom(name)
    return type(name)=="string" and #name<=24 and name:match("^[A-Za-z][A-Za-z0-9]*$")~=nil
end
M.channels = {"Raid", "Group", "Tell next", "Silent", M.hidden}
-- The chat client supplies the speaker. These literals also narrow the host's chat events.
M.calls = {heal="Healing ", skip="Skipping ", relay="Handoff for ", sos="Extra heals needed on "}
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

function M.defaults(player)
    return {style=M.styles[1], interval=3, spell="Complete Heal", target="", order=player,
        preset="Even CCH", second="", lane=1, cast=10, recovery=2.5, recast=0, buffer=0,
        backup="", groups="", other="", gaps="", channel="Raid", follow=true, compact=false}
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
    local shared = table.concat({c.style,c.target,c.order,c.backup,tostring(c.interval),c.channel,
        table.concat(plan.gaps,","),c.preset,c.second,plan.lane or ""},"|"):lower()
    plan.c,plan.members,plan.chain,plan.relay,plan.timed = c,order,chain,relay,chain and not relay
    plan.aim = target and "tank" or c.style == "Group heal" and "group" or "current"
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
    plan.cycle=elapsed/1000
    if delta~=0 and base.c.preset=="No downtime CCH" then
        plan.warning="Live timing overrides the calculated no-downtime cycle."
    end
    return plan
end

function M.new(host, saved)
    local e = {visible=not host.loadWindow or host.loadWindow(), status={}, events={}, mode="Stopped", index=1, covering=false,
        me=host.me, preview=host.preview or false, revision=0}
    local p,base
    local function note(message)
        e.message = message
        table.insert(e.events,1,message)
        if #e.events > 16 then table.remove(e.events) end
        return message
    end
    local function reset()
        e.index, e.mode, e.covering = 1, "Stopped", false
        e.lastCall,e.lastCallTime=nil,nil
        e.warned=false
        e.left = p and ms(p.gaps[#p.order] or p.c.interval) or 0
        e.duration = e.left
    end
    local function apply(plan)
        p,base = plan,plan
        e.config = p.c
        e.status = {}
        e.revision = e.revision + 1
        reset()
    end
    function e.applyLive(target,second,delay)
        local adjusted,why=M.adjusted(base,target,second,delay)
        if not adjusted then return false,why end
        p=adjusted
        if e.mode=="Stopped" then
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
        note("Plan loaded. Start when ready.")
    else
        e.config = M.defaults(host.me)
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
    function e.tick()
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
        e.index, e.covering, e.left = e.index % #p.order + 1, false, ms(p.gaps[e.index])
        e.warned=false
        e.duration = e.left
        if e.mode == "Listening" and blocked() then e.mode = "Paused" end
        if e.mode == "Running" or e.mode == "Missed" then
            if blocked() then
                e.mode = "Paused"
                note(active() .. " is unavailable. Cover or skip.")
            else run() end
        end
        if e.mode=="Running" or e.mode=="Listening" then announceTurn() end
    end

    local function tag()
        local scope=p.c.channel==M.hidden and host.ucsScope and "|"..host.ucsScope or ""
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
    local function chat(kind,index)
        local channel=p.c.channel
        if channel=="Silent" then return end
        if channel==M.hidden then return M.hidden.."  /  "..(host.ucsAudience or "").."  /  "..callText(kind,index) end
        local prefix=channel=="Raid" and "/rsay" or channel=="Group" and "/gsay" or "/tell "..nextName(index)
        if M.joined(channel) then
            -- Previews can show a logical name before the player joins. Only a resolved /n may be sent.
            prefix=(host.resolve and host.resolve(channel)) or channel
        end
        return prefix.." "..callText(kind,index)
    end
    local function matchCall(body,sender,kind,index,mirror)
        local expected=callText(kind,index)
        if p.c.channel==M.hidden or mirror then
            if same(body,"C1 "..p.tag.." "..expected) then return expected end
            return
        end
        if same(body,expected) or (body:sub(1,1)=="[" and same(body,callText(kind,index,sender))) then
            return expected
        end
    end

    -- Incoming chat is advisory only. Match the expected sender, channel and entire current turn.
    function e.receive(sender, channel, body, mirror)
        if not name(sender) or type(body)~="string" or type(channel)~="string" then return end
        if not p or not p.chain or not p.c.follow or channel=="Silent"
            or (mirror and not (p.c.channel=="Raid" or M.joined(p.c.channel)))
            or (not mirror and not same(channel,p.c.channel))
            or e.mode == "Stopped" or e.mode == "Paused" or same(sender,e.me) then return end
        -- Only a named member of this lane or its backup can signal an emergency.
        if e.alert and body:lower():find("extra heals needed on ",1,true) then
            local slot
            for i,who in ipairs(p.order) do if same(who,sender) then slot=i break end end
            if slot or same(sender,p.c.backup) then
                if matchCall(body,sender,"sos",slot,mirror) then
                    local key=sender:lower().."|"..tank(slot)
                    local now=host.now()
                    if e.lastSos~=key or now-e.lastSosTime>=900 then
                        e.lastSos,e.lastSosTime=key,now
                        e.alert("sos",tank(slot))
                    end
                end
            end
            return
        end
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
            config=e.config, revision=e.revision, message=e.message, events=e.events, configured=p ~= nil,
            mode=e.mode, left=e.left, status=e.status, covering=e.covering, roster=e.roster or {},
            gems=e.gems or {}, current=e.current or "", zone=e.zone, compact=e.config.compact,
            presets=M.presets.names, inbox=e.inbox, presetInbox=e.presetInbox,
            liveActive=e.liveActive,liveObserver=e.liveObserver,liveInvite=e.liveInvite,
            openSync=e.openSync, openAlerts=e.openAlerts, lookup=lookup}
        if p then
            s.tank,s.targets,s.lane,s.warning=tank(),p.targets,p.lane,p.warning
            s.order,s.active,s.next,s.scheduled = p.order,active(),nextName(),scheduled()
            s.chain,s.timed,s.relay,s.aim,s.blocked = p.chain,p.timed,p.relay,p.aim,blocked()
            s.gaps,s.offsets,s.cycle = p.gaps,p.offsets,p.cycle
            s.duration = e.duration
            s.turn,s.token,s.tag = same(e.me,s.active),tag(),p.tag
        end
        return s
    end

    -- Use the same lane selection, target rules and rounded offsets for a draft as for play.
    function e.schedule(c)
        local plan,why=M.parse(c,e.me)
        if not plan then return {error=why} end
        return {gap=plan.gaps[1],cycle=plan.cycle,count=#plan.order,lane=plan.lane,
            order=plan.order,offsets=plan.offsets,targets=plan.targets,warning=plan.warning}
    end

    local function mySlot()
        if p.chain then
            for i,who in ipairs(p.order) do if same(who,e.me) then return i end end
        end
    end
    function e.draft(kind)
        if not p or (kind ~= "heal" and kind ~= "skip" and kind ~= "sos") then return end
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
        return {label=("LL " .. label .. " " .. subject):sub(1,15),
            line="/lifeline " .. kind .. " " .. tag(), effect=effect, chat=chat(kind,index) or "",
            token=tag()}
    end

    -- The only route to host.cast is a button activation or a matching player command.
    local function press(kind, token)
        if not p or token ~= tag() then return note("Plan changed. Review the hotbutton again.") end
        if not e.draft(kind) then return note("Action is unavailable for this plan.") end
        if kind ~= "sos" then
            if not same(active(),e.me) then return note("Waiting for " .. active() .. ". Use Mark called to resync.") end
            if kind == "heal" and blocked() then return note("Unavailable. Set Ready or skip.") end
        end
        if not host.present() then return note("No active character in this zone.") end
        if M.joined(p.c.channel) and not (host.resolve and host.resolve(p.c.channel)) then
            return note("Cannot verify "..p.c.channel..". Check /list before pressing again.")
        end
        local hidden=p.c.channel==M.hidden
        if hidden and not (host.ucsStatus and host.ucsStatus()=="ready" and host.sendUcs) then
            return note("Hidden UCS unavailable. Check Sync or change the call channel.")
        end
        if host.canSend and not host.canSend(p.c.channel) then
            return note("Channel unavailable. Join the raid or group, or change channels.")
        end
        if kind == "heal" and not p.relay then
            local ok, why = host.cast(p.c.spell,p.aim,tank())
            if not ok then return note(why) end
        end
        local missedMirror=false
        if hidden then
            -- Keep the turn tag off the chat path. A refused send must never retry the cast.
            if not host.sendUcs("C1 "..p.tag.." "..callText(kind,mySlot())) then
                if kind=="heal" and not p.relay then
                    advance()
                    return note("Cast requested. UCS call failed. Tell the next healer manually.")
                end
                return note("UCS call failed. Check Sync before trying again.")
            end
        else
            local line = kind=="sos" and e.draft(kind).chat or chat(kind)
            if line and (line:sub(1,1)~="/" or host.send(line) == false) then
                return note("Channel unavailable. Check chat and mark the turn manually.")
            end
            if p.chain and e.mirror and (p.c.channel=="Raid" or M.joined(p.c.channel)) then
                local index=kind=="sos" and mySlot() or e.index
                missedMirror=e.mirror("C1 "..p.tag.." "..callText(kind,index))==false
            end
        end
        note(kind == "sos" and "Emergency call requested." or kind == "skip" and "Turn skipped." or
            p.relay and "Next call requested." or "Cast requested for " .. p.c.spell .. ".")
        if kind ~= "sos" then advance() end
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
            if e.planChanged then e.planChanged() end
            apply(plan)
            note("Plan saved. Rotation reset.")
            return true
        elseif not p then return note("Configure a plan first.")
        elseif action == "heal" or action == "skip" or action == "sos" then return press(action,value)
        elseif action == "stop" then reset() note("Rotation reset.")
        elseif action == "run" and p.chain then
            if e.mode == "Running" or e.mode == "Listening" then
                e.mode = "Paused"
            elseif e.mode ~= "Missed" and not blocked() then
                local starting=e.mode=="Stopped"
                if p.timed then run() else e.mode = "Listening" end
                if starting then announceTurn() end
            end
        elseif action == "mark" and p.chain then
            note("Marked " .. active() .. " called locally.")
            advance()
        elseif action == "jump" and p.chain and p.order[value] then
            reset()
            e.index = value
            e.left = ms(p.gaps[(value-2)%#p.order+1])
            e.duration = e.left
            note("Resynced to " .. active() .. ".")
        elseif action == "cover" and p.chain then
            if p.c.backup ~= "" and ready(p.c.backup) and not e.covering then
                e.covering = true
                note(active() .. " covers " .. scheduled() .. " for this turn.")
                announceTurn()
            end
        elseif action == "status" and (contains(p.order,value) or value == p.c.backup or value == e.me)
            and contains({"Ready","OOM","Break","Offline"},extra) then
            e.status[value] = extra
            if blocked() and (e.mode == "Running" or e.mode == "Listening") then e.mode = "Paused" end
            note(value .. " / " .. extra)
        end
    end
    return e
end

return M
