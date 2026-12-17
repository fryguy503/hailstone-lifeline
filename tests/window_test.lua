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
function state.schedule(c)
    local p,why=engine.parse(c,host.me)
    if not p then return {error=why} end
    return {gap=p.gaps[1],cycle=p.cycle,count=#p.order}
end
local connect=dofile("lifeline/sync.lua")
local sync=connect(engine,host,state)
state.sync=sync.action
local function noop() end
local function enum() return setmetatable({}, {__index=function() return 1 end}) end
local function ok() return true,true end
local function zero() return 0,0 end
local window, click, slots, pickup = nil,nil,{},nil
local ui = {
    Col=enum(), Cond=enum(), StyleVar=enum(), WindowFlags=enum(),
    GetIO=function() return {uiScale=1,width=1280,height=720} end,
    Begin=ok, BeginChild=ok, BeginCombo=function() return false end,
    GetCursorScreenPos=zero, CalcTextSize=zero, GetContentRegionAvail=function() return 360,280 end,
    Checkbox=function(_,v) return v,false end, IsItemHovered=function() return false end,
    InputText=function(id,v)
        return ({["##target"]="Thorne",["##order"]="Liora, Aldren",["##backup"]="Brom"})[id] or v
    end,
    Button=function(label)
        if label == click then click=nil return true end
        return false
    end,
    window=function(name,fn) assert(name=="Lifeline") window=fn end
}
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
