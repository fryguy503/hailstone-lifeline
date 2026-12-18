-- Exercise the shipped Modern entry plus its controller through simulated UI activations.
local engine = dofile("lifeline/engine.lua")
engine.presets = dofile("lifeline/presets.lua")
engine.comms = dofile("lifeline/comms.lua")
local ms,casts,calls = 0,0,0
local host = {me="Liora", now=function() return ms end, save=function() return true end,
    epoch=function() return 1700000000+ms//1000 end,
    canSend=function() return true end,
    present=function() return true end,
    cast=function() casts=casts+1 return true end, send=function() calls=calls+1 end}
local state = engine.new(host)
state.preset = engine.presets.apply
function host.loadLibrary() return {} end
function host.saveLibrary(settings) host.presets=settings return true end
local library=dofile("lifeline/library.lua")(engine,host)
state.library=library.action
local snapshot=state.snapshot
state.snapshot=function()
    local s=snapshot()
    s.libraryRevision=library.revision
    return s
end
local connect=dofile("lifeline/sync.lua")
local sync=connect(engine,host,state,library)
state.sync=sync.action
local function noop() end
local function enum() return setmetatable({}, {__index=function() return 1 end}) end
local function ok() return true,true end
local function zero() return 0,0 end
local window, click, slots, pickup = nil,nil,{},nil
local inputs={["##target"]="Thorne",["##order"]="Liora, Aldren",["##backup"]="Brom"}
local ui = {
    Col=enum(), Cond=enum(), StyleVar=enum(), WindowFlags=enum(), ButtonFlags=enum(),
    GetIO=function() return {uiScale=1,width=1280,height=720} end,
    GetWindowPos=zero, GetWindowSize=function() return 378,244 end,
    Begin=ok, BeginChild=ok, BeginCombo=function() return false end,
    GetCursorScreenPos=zero, CalcTextSize=zero, GetContentRegionAvail=function() return 360,280 end,
    Checkbox=function(_,v) return v,false end, IsItemHovered=function() return false end,
    InputText=function(id,v) return inputs[id] or v end,
    Button=function(label)
        if label == click then click=nil return true end
        return false
    end,
    window=function(name,fn) assert(name=="Lifeline") window=fn end
}
ui.IsItemFocused=ui.IsItemHovered
ui.InvisibleButton=ui.Button
for name in ("SetNextWindowSize SetNextWindowSizeConstraints SetNextWindowPos PushStyleColor PopStyleColor " ..
    "PushStyleVar PopStyleVar PushFont PopFont End EndChild EndCombo Separator Text TextWrapped TextColored " ..
    "BeginDisabled EndDisabled SameLine SetNextItemWidth BeginGroup EndGroup DrawRectFilled DrawText Dummy " ..
    "DrawCircleFilled DrawCircle DrawLine"):gmatch("%S+") do ui[name]=noop end
local api = {
    plugins={Get=function(name) assert(name=="script:lifeline") return state end},
    socials={Free=function() for n=3,119 do if not slots[n] then return n end end end,
        ToCursor=function(n) pickup=n return true end},
    chat={Filters=function() return {{id=13,name="RaidHeals"}} end},
    luasocials={Get=function(n) return slots[n] end, Set=function(n,item) slots[n]=item return true end},
    cursor={HoldingButton=function() return false end,Attachment=noop}
}
local env = setmetatable({ui=ui,hs={UI=api}}, {__index=_G})
function env.dofile(path)
    return assert(loadfile("lifeline/ui/modern/"..path,"t",env))()
end
env.dofile("lifeline.lua")
local function draw(button)
    click=button
    window()
    assert(not click, "Missing UI control "..tostring(click))
end

-- Route a real ready check and its private replies between the visible window
-- and the rest of a synthetic raid. Leave the test's ordinary chat counts intact.
local function raid()
    local c=state.config
    local peers,previous,lines={[host.me]=state},host.send,{}
    local function sender(who)
        return function(line)
            if who==host.me then lines[#lines+1]=line end
            local dest,body=line:match("^/tell (%a+) (.+)$")
            if dest then peers[dest].receive(who,"Tell next",body)
            else
                for name,peer in pairs(peers) do
                    if name~=who then peer.receive(who,"Raid",assert(line:match("^/rsay (.+)$"))) end
                end
            end
            return true
        end
    end
    for who in (c.order..","..c.backup):gmatch("%a+") do
        if who~=host.me then
            local h={me=who,now=host.now,epoch=host.epoch,present=host.present,canSend=host.canSend,
                cast=function() return true end,send=sender(who)}
            peers[who]=engine.new(h,c)
        end
    end
    host.send=sender(host.me)
    local lead=peers[state.snapshot().order[1]]
    local function ready()
        for _,peer in pairs(peers) do
            if peer~=lead and peer~=state then peer.act("reply",peer.snapshot().check.id,"Ready") end
        end
    end
    local function restore() host.send=previous end
    local function finish(start,keep)
        if lead==state then draw(start or "Start chain") else lead.act("begin",lead.snapshot().check.id) end
        assert(not state.snapshot().needsCheck and not state.snapshot().check)
        if not keep then restore() end
    end
    return lead,ready,finish,peers,restore,lines
end
draw()
draw("Next   /   Team & spell")
-- Exercise the compatibility path explicitly before testing Hidden UCS below.
function ui.BeginCombo(id) return id=="##internal" end
function ui.Selectable(value) return value=="Use visible chat" end
draw("Next   /   Timing & calls")
draw()
function ui.BeginCombo() return false end
draw("Next   /   Review")
inputs={["##saveName"]="Friday raid"}
draw("Save preset")
assert(host.presets["Friday raid"].target=="Thorne" and not state.snapshot().configured)
inputs={}
draw("Save plan")
assert(state.snapshot().configured)
draw("Assignments")
draw("Hotbuttons")
draw("Review empty slot")
draw("Cancel")
assert(not slots[3])
draw("Review empty slot")
draw("Confirm save")
assert(slots[3].lines[1]==state.draft("heal").line and not pickup)
draw("Pick up social 4")
assert(pickup==3)
draw("Chain")
local _,ready,finish,peers=raid()
local function disabled(label)
    local action=state.act
    state.act=function() error("Expected disabled "..label) end
    draw(label)
    state.act=action
end
disabled("Cast heal")
disabled("Skip")
disabled("Cover")
disabled("2##jump2")
draw("Start")
local check=state.snapshot().check
assert(check.owner and check.count==1 and check.total==3 and check.left==60)
disabled("Start chain")
disabled("Start & Cast")
peers.Aldren.act("reply",check.id,"Not ready")
local replies={}
function ui.TextColored(_,_,_,_,label) replies[label]=true end
draw()
assert(replies.Aldren and replies["Not ready"] and replies.Brom and replies.Waiting)
draw("Recheck")
assert(state.snapshot().check.id~=check.id and state.snapshot().check.replies.Aldren=="Waiting")
draw("Compact")
ready()
assert(state.snapshot().check.complete and casts==0 and calls==0)
finish()
assert(state.snapshot().mode=="Running")
print("Modern opener checks the full team, reviews replies, rechecks and starts from compact view")
ms=10000
draw()
assert(state.snapshot().mode=="Missed" and casts==0 and calls==0)
draw("Cast late")
assert(casts==1 and calls==1 and state.snapshot().active=="Aldren")
draw("Called")
draw("Full")
draw("SOS")
assert(casts==1 and calls==2)
print("Modern setup, review, manual pickup, compact late cast and recovery passed")
draw("Sync")
draw("Distribute hotkeys")
assert(sync.action("view").queued==0 and calls==2)
draw("Confirm send")
assert(sync.action("view").queued==2 and calls==2)
sync.pulse()
draw("Stop sharing")
assert(sync.action("view").queued==0 and calls==3)
state.roster={aldren={name="Aldren"}}
local c=engine.presets.apply(state.config,"No downtime CCH")
c.order,c.target="Aldren, Mira, Liora, Tamsin, Cora","Vera"
local h={me="Aldren",now=host.now,canSend=host.canSend,present=host.present,
    send=function(line) sync.receive("Aldren","Raid",line:match("%[LL .+$")) end}
local opener=engine.new(h,c)
local leader=connect(engine,h,opener)
assert(leader.action("send","Raid",leader.action("view").id))
leader.pulse()
assert(state.snapshot().inbox and not slots[4] and calls==3 and casts==1)
draw("Sync   (1)")
draw("Accept plan")
assert(calls==4 and state.config.target=="Vera" and not slots[4])
draw("Review hotkey set")
assert(not slots[4])
draw("Confirm set")
assert(slots[4].lines[1]==state.draft("heal").line and slots[5].lines[1]==state.draft("skip").line)
assert(slots[6].lines[1]==state.draft("sos").line and slots[3].name=="LL Heal Thorne" and pickup==3)
draw("Pick up 5   /   LL Heal Vera")
assert(pickup==4)
draw("Mark ready")
assert(calls==5 and casts==1 and state.sync("view").accepted.ready)
draw("Setup")
draw("Discard")
print("Modern coordinator, inbox review, set save, manual pickup and explicit ready passed")
local preview
function host.loadAlerts() end
function host.saveAlerts(settings) host.settings=settings return true end
local mq={TLO={Plugin=function() return {IsLoaded=ok} end,SentinelNotify={Status=function() return "v1:ready" end}},
    cmd=function(line) preview=line end}
state.alerts=dofile("lifeline/alerts.lua")(mq,host).action
function ui.Checkbox(label,v)
    if click==label then click=nil return not v,true end
    return v,false
end
draw("Alerts")
draw("Use Sentinel when available")
draw("Backup and SOS")
assert(not host.settings and not preview)
draw("Save alerts")
assert(host.settings.enabled and not host.settings.support and host.settings.coordination==false and not preview)
draw("Ready checks & cover replies")
draw("Save alerts")
assert(host.settings.coordination and not host.settings.support)
draw("Preview alert")
assert(preview=="/sentinel notify lifeline test banner -" and calls==5 and casts==1)
draw("Use Sentinel when available")
draw("Save alerts")
assert(not host.settings.enabled)
print("Modern opt-in, category selection, preview and opt-out passed")

local display={}
function ui.DrawText(_,_,_,_,_,_,label) display[label]=true end
local function checkWaiting(expected)
    display={}
    draw()
    assert(display[expected],expected.." missing from the rotation")
    for label in pairs(display) do assert(not label:match("^%d+%.%ds$"),"Unexpected countdown: "..label) end
end
draw("Chain")
checkWaiting("Listening")
draw("Pause")
assert(state.snapshot().mode=="Paused")
draw("Resume")
draw("Compact")
ms=ms+60000
checkWaiting("Listening")
draw("Full")
state.act("stop")
draw("Ready")
assert(state.snapshot().mode=="Ready")
local lead,others,launch=raid()
lead.act("run")
disabled("Called")
draw("Compact")
draw("Not ready")
assert(lead.snapshot().check.replies.Liora=="Not ready")
display={}
draw()
assert(display["Not ready sent    /    Aldren"])
draw("Full")
draw("Ready")
display={}
draw()
assert(display["Ready sent"])
draw("Reset")
assert(not state.snapshot().check and lead.snapshot().check.replies.Liora=="Not ready")
lead.act("check",lead.snapshot().check.id)
draw("Assignments")
draw("Ready")
assert(lead.snapshot().check.replies.Liora=="Ready")
others()
launch()
draw("Chain")
checkWaiting("Waiting for call")
lead.act("heal",lead.draft("heal").token)
assert(state.snapshot().active=="Mira" and state.snapshot().mode=="Running")
print("Modern follower waits in both views and joins on the first matching call")

-- A preset can be changed and shared during a rotation without resetting the healer or the clock.
local before=state.snapshot()
draw("Setup")
draw("My presets  (1)")
draw("Edit preset")
draw("Down")
inputs={["##target"]="Avra"}
draw("3   Timing & calls")
draw("2   Team & spell")
inputs={}
draw("4   Review")
draw("Update preset")
assert(host.presets["Friday raid"].target=="Thorne")
draw("Confirm update")
assert(host.presets["Friday raid"].target=="Avra" and host.presets["Friday raid"].order=="Aldren, Liora")
inputs={["##saveName"]="Winter raid"}
draw("Save a copy")
inputs={}
draw("My presets  (2)")
inputs={["##rename"]="Summer raid"}
draw("Rename")
assert(host.presets["Summer raid"] and not host.presets["Winter raid"])
inputs={}
draw("Delete")
draw("Cancel")
assert(host.presets["Summer raid"])
draw("Delete")
draw("Confirm delete")
assert(not host.presets["Summer raid"] and host.presets["Friday raid"])
draw("Share preset")
inputs={["##presetRecipient"]="Nysera"}
draw("Review share")
assert(state.sync("view").queued==0)
draw("Confirm send")
assert(state.sync("view").queued>0 and calls==5)
draw("Stop sharing")
inputs={}
draw("Setup")
draw("1   Style")
draw("On demand")
draw("##style_Group heal")
draw("2   Team & spell")
inputs={["##spell"]="Healing Wave"}
draw()
inputs={["##saveName"]="Group night"}
draw("4   Review")
draw("Save preset")
assert(host.presets["Group night"].style=="Group heal" and host.presets["Group night"].spell=="Healing Wave")
inputs={}
draw("1   Style")
draw("Take turns")
draw("##style_No downtime CCH")
draw("3   Timing & calls")
inputs={["##buffer"]="1"}
draw()
inputs={["##saveName"]="Delay test"}
draw("4   Review")
draw("Save a copy")
local delay=state.schedule(host.presets["Delay test"])
assert(delay.cycle==13.5 and delay.offsets[2]==6.75)
local after=state.snapshot()
assert(before.revision==after.revision and before.mode=="Running" and after.mode==before.mode)
assert(before.active==after.active and before.left==after.left and after.config.target=="Vera" and casts==1 and calls==5)
print("Modern preset editing, reorder, rename, copy, delete, sharing and live draft isolation passed")

local frames={}
local joining=false
function host.ucsStatus() return host.ucsEnabled and (joining and "joining" or "ready") or "off" end
function host.setUcs(enabled) host.ucsEnabled=enabled return true end
function host.sendUcs(line) frames[#frames+1]=line return true end
local selection
function ui.BeginCombo(id) return id==selection end
function ui.Selectable(label)
    if label==(selection=="##channel" and "Off" or "Hidden UCS") then selection=nil return true end
    return false
end
function ui.EndCombo() end
draw("Sync")
draw("Distribute")
selection="##distribution"
draw()
assert(not selection and not host.ucsEnabled)
joining=true
draw("Hidden UCS")
assert(host.ucsEnabled and state.snapshot().ucs=="joining")
joining=false
draw("Redistribute hotkeys")
draw("Confirm send")
assert(sync.action("view").route=="Hidden UCS" and #frames==0)
ms=ms+1300
sync.pulse()
assert(frames[1]:match("^SY1 P ") and calls==5)
sync.cancel()
draw("Presets")
selection="##presetRoute"
draw()
assert(not selection)
draw("Review share")
draw("Confirm send")
ms=ms+1300
sync.pulse()
assert(frames[2]:match("^SY1 T ") and calls==5)
sync.cancel()
draw("Setup")
draw("3   Timing & calls")
selection="##channel"
draw()
assert(not selection)
draw("4   Review")
draw("Save plan")
assert(state.config.channel=="Hidden UCS" and state.draft("heal").chat:match("^Hidden UCS"))
draw("Sync")
draw("Hidden UCS")
assert(not host.ucsEnabled and calls==5 and casts==1)
print("Modern Hidden UCS opt-in, hotkeys, presets, independent call route and opt-out passed")

host.ucsCustom,host.ucsMode=true,"Auto raid"
host.ucsAudience,host.ucsScope="LLRaid12345678","initial"
function host.setAudience(mode,name,enabled)
    host.ucsMode,host.ucsAudience,host.ucsEnabled=mode,name,enabled
    host.ucsScope=mode..name
    return true
end
draw("UCS channel")
draw("Generate raid channel")
assert(host.ucsMode=="Auto raid" and not host.ucsEnabled)
draw("Save & join")
assert(host.ucsMode=="Named" and host.ucsAudience:match("^LL%x+$") and host.ucsEnabled)
local first=host.ucsAudience
draw("Auto join & leave quietly")
inputs={["##ucsName"]="Healers2"}
draw("Save & listen")
assert(host.ucsMode=="Joined only" and host.ucsAudience=="Healers2" and host.ucsEnabled)
inputs={}
draw("Save only")
assert(not host.ucsEnabled and host.ucsAudience=="Healers2")
function api.chat.Filters()
    return {{id=12,name="HSAddons"},{id=13,name="Healers2"},{id=14,name=first}}
end
local choices={}
function ui.BeginCombo(id) return id=="##distribution" or id=="##channel" end
function ui.Selectable(value) choices[value]=true return false end
draw("Distribute")
assert(choices["/3 "..first] and choices["/1 HSAddons"] and not choices["/2 Healers2"])
draw("Setup")
draw("3   Timing & calls")
assert(choices["@"..first] and not choices["@Healers2"] and choices["@HSAddons"])
assert(calls==5 and casts==1 and #frames==2)
print("Modern channel selection, draft generation, manual membership and hidden route filtering passed")

-- Script-level tests exercise live delivery between clients. Here the bridge records
-- only what the player actually confirms in the shipped Modern window.
local live={
    active=true,coordinator="Liora",role="Coordinator",token="session1",target="Thorne",second="Vera",noticeRoute="Raid",
    timed=true,delay=3,baseDelay=3,canManage=true,canTank=true,canDelay=true,capable=true,
    preset="Staggered CCH",count=4,cycle=12,minGap=1,maxGap=5,warning="Review the spell timing",
    access="Coordinator",delegates="",failover=false,allowTank=true,allowDelay=true,
    message="Live for this raid",last="Mira changed tank",
    history={"Mira changed tank","Brom changed timing","Liora changed permissions","Started by Liora"}
}
local requests,contents={},{}
local offered,comboId,comboValue
local labels={}
function ui.TextColored(_,_,_,_,value) contents[#contents+1]=value end
function ui.TextWrapped(value) contents[#contents+1]=value end
function ui.BeginCombo(id) return id==comboId end
function ui.Selectable(value)
    labels[value]=true
    if value==comboValue then comboId=nil return true end
end
local function choose(id,label)
    comboId,comboValue,labels="##"..id,label,{}
    draw()
    assert(not comboId,"Missing option "..label)
end
local function shown(substring)
    return table.concat(contents," "):find(substring,1,true)
end
local function latest(action)
    local last=requests[#requests]
    assert(last and last.action==action,"Expected "..action)
    return last.value
end
function state.sync(action,key,value)
    if action=="live" then return live end
    if action=="previewLive" then return "/rsay Reviewed "..value.field end
    if action=="view" then
        local v=sync.action("view")
        v.offer=offered
        return v
    end
    if action=="accept" then
        assert(key==offered.ticket)
        offered,state.inbox=nil,nil
    elseif action=="observe" then assert(key==live.invitation.ticket)
    elseif action~="send" then assert(key==live.token,"Stale action sent to the bridge") end
    requests[#requests+1]={action=action,key=key,value=value}
    return true
end
state.roster={}
for _,name in ipairs({"Liora","Thorne","Vera","Brom","Mira","Orin","Aldren"}) do
    state.roster[name:lower()]={name=name,present=true,mana=60}
end
state.roster.orin.dead=true
state.roster.aldren.present=false
state.current,state.liveActive="Mira",true
host.ucsMode,host.ucsAudience,host.ucsEnabled="Auto raid","LLRaid12345678",true
local original=state.snapshot()
draw("Chain")
draw("Compact")
local button=ui.Button
local size,position,getSize,getPosition=ui.SetNextWindowSize,ui.SetNextWindowPos,ui.GetWindowSize,ui.GetWindowPos
ui.Cond={Always=1,FirstUseEver=2}
local width,height,x,y=434,310,702,410
function ui.SetNextWindowSize(w,h,cond) if cond==ui.Cond.Always then width,height=w,h end end
function ui.SetNextWindowPos(left,top,cond) if cond==ui.Cond.Always then x,y=left,top end end
function ui.GetWindowSize() return width,height end
function ui.GetWindowPos() return x,y end
local drawn={}
function ui.Button(label,...)
    drawn[label]=true
    return button(label,...)
end
local function footer(swap,delay)
    drawn={}
    draw()
    assert(state.snapshot().compact and (drawn["Swap to target"]==true)==swap and (drawn.Delay==true)==delay)
    assert(drawn["Cast heal"] or drawn["Cast late"] or drawn["Call next"])
end
local beforeCasts,beforeCalls=casts,calls
live.canTank,live.canDelay=false,false
footer(false,false)
live.canTank=true
footer(true,false)
assert(width==434 and height>310 and x==702 and y+height==720)
for _,target in ipairs({"","Thorne","Vera","Orin","Aldren","Unknown"}) do
    state.current=target
    draw("Swap to target")
    footer(true,false)
end
state.current="Mira"
live.canTank,live.canDelay=false,true
footer(false,true)
draw("Delay")
draw()
assert(width==434 and height>400 and y+height==720)
live.canDelay=false
footer(false,false)
assert(width==434 and height==310 and x==702 and y==410)
live.canTank,live.canDelay=true,true
footer(true,true)
draw("Swap to target")
draw("Confirm swap") -- alternating plans require an explicit slot
assert(#requests==0)
choose("quickTank","Second tank")
state.current="Brom"
contents={}
footer(true,true)
assert(shown("Target changed") and not drawn["Confirm swap"])
state.current="Mira"
draw("Swap to target")
choose("quickTank","Second tank")
draw("Confirm swap")
assert(#requests==1 and latest("adjust").field=="second" and latest("adjust").value=="Mira")
assert(latest("adjust").fromTarget and latest("adjust").announce and latest("adjust").reviewed=="/rsay Reviewed second")
live.second=""
draw("Swap to target")
draw("Cancel")
draw("Swap to target")
live.token="new-token"
footer(true,true)
draw("Swap to target")
joining=true
footer(false,false)
joining=false
draw("Swap to target")
draw("Announce to Raid")
draw("Confirm swap")
assert(#requests==2 and latest("adjust").field=="target" and not latest("adjust").announce)
draw("Delay")
draw("Apply delay") -- unchanged
inputs={["##liveSeconds"]="2.4"}
draw("Apply delay") -- one staggered gap falls below 0.5
assert(#requests==2)
inputs={["##liveSeconds"]="3"}
draw("+0.1 s")
inputs={}
draw("Announce to Raid")
draw("+0.1 s")
draw("Apply delay")
assert(#requests==3 and latest("adjust").field=="delay" and latest("adjust").value==3.2)
assert(not latest("adjust").announce and not latest("adjust").fromTarget)
draw("Delay")
draw("-0.1 s")
draw("Full")
draw("Compact")
footer(true,true)
assert(#requests==3 and casts==beforeCasts and calls==beforeCalls)
live.token,live.second,requests,ui.Button="session1","Vera",{},button
ui.SetNextWindowSize,ui.SetNextWindowPos,ui.GetWindowSize,ui.GetWindowPos=size,position,getSize,getPosition
print("Compact live actions respect each permission, stale targets, alternating tanks, delay limits and confirmations")
draw("Live")
assert(not state.snapshot().compact and #requests==0)
contents={}
draw("Use my target")
local _,latestCount=table.concat(contents," "):gsub("Mira changed tank","")
assert(latestCount==1 and shown("Started by Liora") and shown("EDIT ACCESS") and shown("Coordinator only"))
draw("Review change")
draw("Cancel")
assert(#requests==0 and shown("REVIEW LIVE CHANGE"))
draw("Review change")
live.token="session2"
contents={}
draw()
assert(shown("Session changed") and not shown("REVIEW LIVE CHANGE"))
draw("Second tank")
choose("liveTank","Brom")
assert(not labels.Orin and not labels.Aldren and not labels.Thorne and not labels.Vera)
draw("Review change")
state.roster.brom.dead=true
draw("Confirm change") -- disabled while the candidate is unavailable
assert(#requests==0)
draw("Cancel")
state.roster.brom.dead=false
draw("Use my target")
draw("Review change")
draw("Confirm change")
assert(#requests==1 and latest("adjust").field=="second" and latest("adjust").value=="Mira")
assert(latest("adjust").announce and latest("adjust").reviewed=="/rsay Reviewed second")
draw("Delay")
inputs={["##liveSeconds"]="2.34"}
draw("Review change")
inputs={["##liveSeconds"]="1."}
draw("Review change")
inputs={["##liveSeconds"]="2.4"}
draw("Review change")
assert(#requests==1 and shown("Every gap must stay") and shown("Review the spell timing"))
inputs={["##liveSeconds"]="59"}
draw("Review change")
assert(#requests==1)
live.preset,live.minGap,live.maxGap,live.baseDelay="No downtime CCH",2.999,3.001,3.001
inputs={["##liveSeconds"]="2.4"}
draw("Review change")
draw("Announce to Raid")
contents={}
draw("Confirm change")
assert(shown("2.399s to 2.401s") and shown("12s to 9.6s") and shown("overrides the no-downtime cycle"))
inputs={}
assert(#requests==2 and latest("adjust").field=="delay" and latest("adjust").value==2.4)
assert(not latest("adjust").announce)
draw("Refresh")
assert(#requests==3 and requests[3].action=="refreshLive")
print("Modern Live opens separately, reviews both tanks and delay, rejects stale or invalid changes and refreshes")

draw("Permissions")
choose("liveAccess","Named delegates")
inputs={["##liveDelegates"]="Mira, Liora"}
draw("Review permissions")
inputs={["##liveDelegates"]="Mira, Brom"}
draw("Allow any raid member during coordinator downtime")
draw("Allow delay changes")
draw("Review permissions")
assert(#requests==3)
draw("Confirm permissions")
local sentPolicy=latest("permissions")
assert(sentPolicy.access=="Delegates" and sentPolicy.delegates=="Mira, Brom" and sentPolicy.failover)
assert(sentPolicy.allowTank and not sentPolicy.allowDelay)
inputs={}
choose("liveAccess","Any raid member")
draw("Review permissions")
draw("Confirm permissions")
assert(latest("permissions").access=="Everyone" and not latest("permissions").failover)
live.token,live.role,live.canManage,live.canTank,live.canDelay="session3","Member",false,false,false
live.failover=true
contents={}
draw("Permissions")
assert(shown("Only the connected coordinator") and shown("15s without contact") and not shown("Raid fallback"))
live.grace=7
draw()
assert(shown("Fallback in 7s"))
live.grace=nil
live.dead=true
draw()
assert(shown("Raid fallback   /   Dead"))
live.dead=false
for _,reason in ipairs({"Linkdead","No contact"}) do
    live.failoverReason=reason
    contents={}
    draw()
    assert(shown("Raid fallback   /   "..reason))
end
live.failoverReason=nil
contents={}
draw()
assert(not shown("Raid fallback"))
draw("Leave live")
draw("Confirm leave")
assert(#requests==6 and requests[6].action=="leaveLive")
state.liveActive,state.liveInvite=false,"Mira"
live={active=false,capable=true,invitation={sender="Mira",target="Thorne",ticket="observer1"}}
local configured=state
state=engine.new(host)
state.sync,state.liveInvite=configured.sync,"Mira"
assert(not state.snapshot().configured)
draw("Live!")
assert(#requests==6)
draw("Join as observer")
assert(#requests==7 and requests[7].action=="observe")
state=configured
state.liveInvite=nil
print("Modern permissions, explicit observer invitation, coordinator downtime fallback and safe exit passed")

env.dofile("lifeline.lua")
draw("Sync")
draw("Distribute")
local shareLabel=sync.action("view").version and "Redistribute hotkeys" or "Distribute hotkeys"
draw(shareLabel)
joining=true
draw(shareLabel) -- refused, and must not become a visible distribution
assert(#requests==7)
joining=false
draw(shareLabel)
draw("Confirm send")
assert(#requests==8 and requests[8].action=="send" and requests[8].key=="Hidden UCS")
local function showOffer(ticket)
    local c=engine.defaults("Liora")
    c.target,c.order="Thorne","Liora, Aldren"
    state.inbox="Aldren"
    offered={sender="Aldren",ticket=ticket,id="00000001",live=true,route="Hidden UCS",
        config=c,cycle=6,spell=c.spell,slot={role="#1",target=c.target,next="Aldren",offset=0},drafts={}}
    draw("Sync   (1)")
end
showOffer("offerA")
draw("Follow live changes")
draw("Accept plan")
assert(latest("accept").live==false)
showOffer("offerB")
draw("Accept plan")
assert(latest("accept").live==true)
assert(calls==5 and casts==1 and #frames==2 and state.snapshot().token==original.token)
print("Modern distribution uses quiet UCS by default and exposes independent live consent on each offer")

local backup=engine.defaults("Liora")
backup.internal=false
backup.target,backup.order,backup.backup,backup.spell="Thorne","Aldren, Mira","Liora","Nature's Touch"
assert(state.act("save",backup))
draw("Chain")
checkWaiting("Standby")
draw("Compact")
ms=ms+60000
checkWaiting("Standby")
local caller,cleric,start,team,restore=raid()
caller.act("run")
cleric()
assert(not caller.snapshot().check.complete)
draw("Ready")
start(nil,true)
disabled("Cover")
caller.act("cover")
assert(state.snapshot().pendingCover.mine and not state.snapshot().turn and caller.snapshot().turn)
display={}
draw()
assert(display["COVER REQUEST"] and display["10s"] and not display["COVER NOW"])
draw("Decline")
assert(not state.snapshot().pendingCover and caller.snapshot().turn and not caller.snapshot().pendingCover)
caller.act("cover")
ms=ms+10000
draw()
assert(not state.snapshot().pendingCover and caller.snapshot().turn and not caller.snapshot().pendingCover)
caller.act("cover")
draw("Full")
draw("Assignments")
contents={}
draw()
assert(shown("COVER REQUEST") and shown("Aldren") and shown("Thorne"))
draw("Accept cover")
assert(caller.snapshot().covering and team.Mira.snapshot().covering)
draw("Chain")
draw("Compact")
local function checkCover()
    display={}
    draw()
    assert(display["COVER NOW"] and display.Thorne and calls==5 and casts==1)
end
checkCover()
draw("Full")
checkCover()
contents={}
draw("Assignments")
assert(shown("COVER NOW") and shown("Thorne"))
draw("Chain")
draw("Cast heal")
assert(calls==5 and casts==2 and state.snapshot().active=="Mira")
checkWaiting("Standby")
disabled("Cover")
restore()
draw("Reset")
assert(state.snapshot().active=="Aldren" and state.snapshot().mode=="Standby" and state.snapshot().needsCheck)
backup.channel="Tell next"
assert(state.act("save",backup))
draw("Local cover")
assert(calls==5 and casts==2 and state.snapshot().covering)
print("Modern standby, cover notification in both views and other tabs, one-turn cast, reset and local cover passed")

local first=engine.defaults("Liora")
first.internal=false
first.target,first.order,first.backup="Thorne","Liora, Aldren","Brom"
assert(state.act("save",first))
local _,answer,begin,rotation,leave,sent=raid()
draw("Start")
answer()
begin("Start & Cast",true)
assert(casts==3 and rotation.Aldren.snapshot().turn and state.snapshot().canResend)
local handoff=sent[#sent]
draw("Compact")
draw("Resend call")
assert(casts==3 and sent[#sent]==handoff and rotation.Aldren.snapshot().turn)
draw("Cover")
assert(state.snapshot().pendingCover.canCancel and rotation.Aldren.snapshot().turn)
draw("Cancel")
assert(not rotation.Brom.snapshot().pendingCover and rotation.Aldren.snapshot().turn)
assert(state.snapshot().sharedStatus)
choose("statusLiora","OOM")
assert(rotation.Brom.snapshot().status.Liora=="OOM")
draw("Full")
comboId="##statusAldren"
labels={}
draw()
assert(not labels.OOM)
comboId=nil
draw("Assignments")
choose("statusLiora","Ready")
assert(rotation.Aldren.snapshot().status.Liora=="Ready")
draw("Chain")
leave()
print("Modern Start & Cast, resend, cover cancellation and shared availability passed")

assert(state.act("save",engine.presets.apply(first,"Call relay")))
local _,responses,relay=raid()
draw("Start")
responses()
local savedButton=ui.Button
function ui.Button(label,...)
    assert(label~="Start & Cast","A relay cannot cast")
    return savedButton(label,...)
end
relay()
ui.Button=savedButton
assert(state.snapshot().mode=="Listening" and casts==3)
print("Modern call relay still launches without a cast action")

-- Cover & Heal requests one cast and hands the turn directly to the next
-- rotation member. A relay has no spell and offers only Accept or Decline.
do
    local function request(plan,compact)
        plan.compact=compact
        assert(state.act("save",plan))
        local leader,answer,begin,others,finish=raid()
        leader.act("run")
        answer()
        draw("Ready")
        begin(nil,true)
        leader.act("cover")
        assert(state.snapshot().pendingCover.mine)
        return leader,others.Mira,finish
    end
    local cast=host.cast
    function host.cast(spell,aim,tank,accept)
        assert(spell=="Nature's Touch" and aim=="tank" and tank=="Thorne")
        assert(accept() and state.snapshot().covering)
        return cast(spell,aim,tank)
    end
    backup.channel="Raid"
    for _,compact in ipairs({false,true}) do
        local leader,nextPlayer,finish=request(backup,compact)
        local before=casts
        draw("Cover & Heal")
        assert(casts==before+1 and nextPlayer.snapshot().turn and not leader.snapshot().pendingCover)
        assert(state.snapshot().mode=="Standby" and not state.snapshot().covering)
        finish()
    end
    local _,_,finish=request(engine.presets.apply(backup,"Call relay"),false)
    function ui.Button(label,...)
        assert(label~="Cover & Heal","A relay backup cannot cast")
        return savedButton(label,...)
    end
    draw("Decline")
    ui.Button=savedButton
    finish()
    host.cast=cast
end
print("Modern Cover & Heal in both views and relay exclusion passed")

-- A manual first turn and a Lifeline check lead are separate roles. Drive
-- both clients through the same view, passing only the selected test traffic.
do
    local hidden,public={},{}
    local function player(who)
        local h={me=who,now=host.now,present=host.present,canSend=host.canSend,epoch=host.epoch,
            ucsEnabled=true,ucsStatus=host.ucsStatus,ucsAudience=host.ucsAudience,save=host.save,
            ucsScope=host.ucsScope,sendUcs=function(line) hidden[#hidden+1]=line return true end,
            send=function(line) public[#public+1]=line return true end,
            cast=function() error("The check and comms test must never cast") end}
        local e=engine.new(h,first)
        e.preset,e.library=engine.presets.apply,library.action
        e.sync=connect(engine,h,e,library).action
        return e
    end
    local original=state
    local lead=player("Liora")
    state=lead
    env.dofile("lifeline.lua")
    draw("Setup")
    draw("3   Timing & calls")
    contents={}
    choose("channel","@HSAddons")
    assert(shown("Here   /1"))
    choose("channel","Group")
    choose("internal","Hidden UCS")
    contents={}
    draw()
    assert(shown("Visible calls") and shown("Internal") and shown(host.ucsAudience))
    draw("2   Team & spell")
    inputs={["##order"]="Aldren, Liora, Mira",["##backup"]=""}
    choose("move","Aldren")
    inputs={}
    draw("Flag selected")
    draw("4   Review")
    draw("Save plan")
    local c=lead.config
    assert(c.internal and c.channel=="Group" and c.follow and c.manual=="Aldren")
    assert(lead.snapshot().opener=="Liora" and lead.snapshot().canTest)
    contents={}
    draw("Assignments")
    assert(shown("/gsay LL 1 CH on Thorne - Liora next") and shown("/gsay LL 1 Ready on Thorne"))
    assert(shown("/gsay 11111 INC CH on %T 11111") and shown("/gsay 11111 Liora you're next!! 11111"))
    draw("Sync")
    draw("Distribute")
    choose("distribution","Hidden UCS")
    assert(not labels["Tells"] and not labels.Group and not labels.Raid)
    draw("Chain")
    draw("Compact")
    draw("Test comms")
    assert(#public==1 and #hidden==1 and not state.snapshot().check)
    local peer=player("Mira")
    assert(peer.act("save",c))
    peer.receive("Liora","Hidden UCS",hidden[1])
    peer.receive("Liora","Group",public[1]:sub(7))
    local id=lead.snapshot().comms.id
    assert(peer.snapshot().comms.id==id and not peer.snapshot().comms.sent)
    state=peer
    assert(peer.snapshot().compact)
    draw("Send test")
    assert(#public==2 and #hidden==2 and peer.snapshot().comms.sent and not peer.snapshot().check)
    lead.receive("Mira","Hidden UCS",hidden[2])
    lead.receive("Mira","Group",public[2]:sub(7))
    ms=ms+1600
    peer.pulseComms()
    assert(#hidden==3)
    lead.receive("Mira","Hidden UCS",hidden[3])
    state=lead
    assert(lead.snapshot().comms.passed and lead.snapshot().comms.total==2)
    draw("Full")
    contents={}
    draw()
    assert(shown("Test passed") and shown("Hidden UCS") and shown("Visible") and shown("Manual"))
    draw("Assignments")
    draw("Review on Chain")
    draw("Close test")
    assert(not lead.snapshot().comms and not lead.snapshot().check)
    draw("Start")
    local check=lead.snapshot().check
    assert(check.owner and check.replies.Aldren=="Manual" and check.count==1)
    peer.receive("Liora","Hidden UCS",hidden[#hidden])
    peer.act("reply",check.id,"Ready")
    lead.receive("Mira","Hidden UCS",hidden[#hidden])
    draw("Confirm##manualAldren")
    assert(lead.snapshot().check.complete)
    draw("Undo ready##manualAldren")
    assert(not lead.snapshot().check.complete)
    lead.receive("Aldren","Group","LL 1 Not ready on Thorne")
    function ui.Button(label,...)
        assert(label~="Start & Cast" and label~="Confirm##manualAldren")
        return savedButton(label,...)
    end
    draw()
    lead.receive("Aldren","Group","LL 1 Ready on Thorne")
    draw("Start chain")
    ui.Button=savedButton
    assert(not lead.snapshot().check and not lead.snapshot().turn and lead.snapshot().active=="Aldren")

    -- The plan can carry custom formats before any player needs a macro.
    draw("Setup")
    draw("2   Team & spell")
    inputs={["##order"]="Liora, Mira",["##manual"]=""}
    draw("Macro formats")
    inputs={}
    local fields={}
    local input=ui.InputText
    function ui.InputText(id,v,limit)
        if id:find("##fmt",1,true) then
            fields[id:sub(3)]=v
            assert(limit==96)
        end
        return input(id,v)
    end
    draw()
    for key,line in pairs(lead.snapshot().formatDefaults) do assert(fields[key]==line) end
    inputs={["##fmtReady"]="/gsay Ready {slot} {tank}"}
    draw()
    inputs={}
    contents={}
    draw()
    assert(shown("slash command"))
    draw("Review plan")
    disabled("Save plan")
    draw("3   Timing & calls")
    draw("Macro formats")
    draw("Restore defaults")
    draw()
    assert(fields.fmtReady==lead.snapshot().formatDefaults.fmtReady)
    local formats={
        fmtHeal="CH {slot} {healer} on {tank} - {next} next!",
        fmtSkip="Skip {slot} on {tank} - {next} next!",
        fmtReady="Ready {slot} on {tank}",
        fmtDecline="Hold {slot} on {tank}",
        fmtIncoming="{marker} INC on %T {marker}",
        fmtNext="{marker} Next up {next}!"
    }
    for key,line in pairs(formats) do inputs["##"..key]=line end
    draw()
    inputs={}
    contents={}
    draw()
    assert(shown("CH 2 Mira on Thorne - Liora next!") and shown("22222 INC on %T 22222"))
    assert(not shown("/gsay") and lead.config.fmtHeal=="")
    ui.InputText=input
    draw("Review plan")
    draw("Save plan")
    assert(lead.config.manual=="")
    for key,line in pairs(formats) do assert(lead.config[key]==line) end
    assert(peer.act("save",lead.config))
    draw("Sync")
    contents={}
    draw("Distribute")
    assert(shown("Custom macro formats"))
    draw("Chain")
    local function switch(start)
        draw(start)
        local check=lead.snapshot().check
        assert(check.canManual.Mira and check.replies.Mira=="Waiting")
        peer.receive("Liora","Hidden UCS",hidden[#hidden])
        draw("Use manual##useManualMira")
        assert(check.replies.Mira=="Manual" and not check.complete and not check.canManual.Mira)
        assert(lead.snapshot().manualNames=="Mira" and lead.config.manual=="")
        assert(public[#public]:find("Ready 2 on Thorne",1,true))
        peer.receive("Liora","Hidden UCS",hidden[#hidden])
        assert(peer.snapshot().check.manualSelf and peer.snapshot().check.response=="Manual")
    end
    switch("Start")
    contents={}
    draw("Assignments")
    assert(shown("/gsay Ready 2 on Thorne") and shown("/gsay CH 2 Mira on Thorne - Liora next!"))
    draw("Review on Chain")
    disabled("Start chain")
    state=peer
    function ui.Button(label,...)
        assert(label~="Ready" and label~="Cast heal" and label~="Cover" and label~="SOS")
        return savedButton(label,...)
    end
    draw("Compact")
    contents={}
    draw()
    assert(shown("/gsay Ready 2 on Thorne"))
    draw("View macros")
    assert(not peer.snapshot().compact)
    draw("Not ready")
    ui.Button=savedButton
    lead.receive("Mira","Hidden UCS",hidden[#hidden])
    state=lead
    draw("Review on Chain")
    assert(lead.snapshot().check.replies.Mira=="Not ready")
    function ui.Button(label,...)
        assert(label~="Use manual##useManualMira" and label~="Confirm##manualMira")
        return savedButton(label,...)
    end
    draw()
    ui.Button=savedButton
    switch("Recheck")
    draw("Confirm##manualMira")
    assert(lead.snapshot().check.complete)
    draw("Start chain")
    peer.receive("Liora","Hidden UCS",hidden[#hidden])
    state=peer
    assert(peer.snapshot().manualSelf and not peer.snapshot().check)
    function ui.Button(label,...)
        assert(label~="Called" and label~="Skip" and label~="Cast heal" and label~="Cover" and label~="SOS")
        return savedButton(label,...)
    end
    draw("View macros")
    contents={}
    draw()
    assert(shown("/gsay Hold 2 on Thorne") and shown("/gsay 22222 Next up Liora!"))
    ui.Button=savedButton
    state=original
end
print("Modern split channels, test receipts and the manual first healer passed")
print("Modern custom macro formats and one-pull manual switch with explicit readiness passed")

local savedVisibility
function host.saveWindow(visible) savedVisibility=visible return true end
ui.Begin=function() return true,false end
draw()
assert(savedVisibility==false and not state.snapshot().visible)
ui.Begin=function() error("Closed window was drawn") end
draw()
print("Modern close button saves the hidden state")
