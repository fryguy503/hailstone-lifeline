local mq = require("mq")
local client = require("hailstone")
local engine = require("engine")
engine.presets = require("presets")
engine.comms = require("comms")
local link = require("sync")
local notifications = require("alerts")
local connect = require("host")

local function inZone()
    local p = client.player()
    return p and p.in_zone and p.spawn_id > 0 and p.name ~= ""
end
while not inZone() do mq.delay(200) end

local host = connect(mq,client,engine)
require("raid")(mq,client,host)
local state = engine.new(host,host.load())
local library = require("library")(engine,host)
local alerts = notifications(mq,host)
state.alert = alerts.emit
local sync = link(engine,host,state,library,require("control"))
host.refresh(state)
host.listen(state,sync)

client.ui_function("snapshot",function()
    local s=state.snapshot()
    s.libraryRevision=library.revision
    return s
end)
client.ui_function("library",library.action)
client.ui_function("draft",state.draft)
client.ui_function("act",state.act)
client.ui_function("sync",sync.action)
client.ui_function("alerts",alerts.action)
client.ui_function("preset",engine.presets.apply)
client.ui_function("timing",host.timing)
client.ui_function("room",host.room)
client.ui_function("schedule",state.schedule)
client.menu("Lifeline","/lifeline")
mq.bind("/lifeline",function(verb, token)
    verb = (verb or ""):lower()
    if verb == "" then state.act("toggle")
    elseif verb == "compact" or verb == "full" or verb == "stop" or verb=="sync" or verb=="alerts" then state.act(verb)
    elseif verb == "heal" or verb == "skip" or verb == "sos" then
        local result = state.act(verb,token)
        if result then print("Lifeline: " .. result) end
    else print("Lifeline: /lifeline [full | compact | sync | alerts | stop]. Create actions in Hotbuttons.") end
end)

local refresh = 0
while true do
    local p = host.present()
    if p then
        if state.zone ~= p.zone_id then sync.leave() alerts.reset() state.act("leaveZone") end
        if mq.gettime() >= refresh then
            host.refresh(state)
            refresh = mq.gettime() + 500
        end
        mq.doevents()
        sync.pulse()
        state.pulseComms()
        state.tick()
    else
        sync.leave()
        alerts.reset()
        mq.flushevents()
        if state.mode ~= "Stopped" then state.act("leaveZone") end
    end
    mq.delay(100)
end
