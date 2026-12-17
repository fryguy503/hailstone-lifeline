-- Exercise the shipped Modern entry plus its controller through simulated UI activations.
local engine = dofile("lifeline/engine.lua")
engine.presets = dofile("lifeline/presets.lua")
local ms,casts,calls = 0,0,0
local host = {me="Liora", now=function() return ms end, save=function() return true end,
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
draw()
draw("Next   /   Team & spell")
draw("Next   /   Timing & calls")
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
draw("Start")
draw("Compact")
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
local leader=connect(engine,h,engine.new(h,c))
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
assert(host.settings.enabled and not host.settings.support and not preview)
draw("Preview alert")
assert(preview=="/sentinel notify lifeline test banner -" and calls==5 and casts==1)
draw("Use Sentinel when available")
draw("Save alerts")
assert(not host.settings.enabled)
print("Modern opt-in, category selection, preview and opt-out passed")

-- A preset can be changed and shared during a rotation without resetting the healer or the clock.
state.act("run")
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
    if label=="Hidden UCS" then selection=nil return true end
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

host.ucsCustom,host.ucsMode,host.ucsDefault,host.ucsRoom=true,"Auto raid","HSAddons","hsaddons"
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
assert(choices["/3 "..first] and not choices["/1 HSAddons"] and not choices["/2 Healers2"])
draw("Setup")
draw("3   Timing & calls")
assert(choices["@"..first] and not choices["@Healers2"] and not choices["@HSAddons"])
assert(calls==5 and casts==1 and #frames==2)
print("Modern channel selection, draft generation, manual membership and hidden route filtering passed")
