-- Local, per-character choices. This module has no access to casting or a chat destination.
local events={turn="turn",due="timing",missed="timing",cover="support",sos="support",
    offer="sync",ready="sync",test="test",check="coordination",declined="coordination",
    requested="coordination",confirmed="coordination"}
local styles={banner=true,chime=true,voice=true}
local function preferences(input)
    local c=type(input)=="table" and input or {}
    return {enabled=c.enabled==true,style=styles[c.style] and c.style or "banner",
        turn=c.turn~=false,timing=c.timing~=false,support=c.support~=false,sync=c.sync~=false,
        coordination=c.coordination==true}
end
local function service(mq)
    if mq.TLO.Plugin("sentinel").IsLoaded()~=true then return "absent" end
    local status=mq.TLO.SentinelNotify.Status()
    if status=="v1:ready" then return "ready" end
    if status=="v1:paused" then return "paused" end
    if status=="v1:unavailable" then return "waiting" end
    return "unsupported"
end

return function(mq,host)
    local a={}
    local prefs=preferences(host.loadAlerts())
    local nextProbe,connection=0,"unchecked"
    local recent={}
    local function probe(force)
        local time=host.now()
        if force or time>=nextProbe then
            local ok,value=pcall(service,mq)
            connection=ok and value or "unavailable"
            nextProbe=time+1000
        end
        return connection
    end
    function a.reset()
        recent,nextProbe,connection={},0,"unchecked"
    end
    function a.emit(event,subject)
        local key=events[event]
        if not prefs.enabled or not key or (event~="test" and not prefs[key]) then return false end
        if subject==nil or subject=="" then subject="-" end
        if type(subject)~="string" or #subject>32 or
            (subject~="-" and not subject:match("^[A-Za-z]+$")) then return false end
        local now=host.now()
        if recent[event] and now-recent[event]<1000 then return false end
        -- Probe again for each cue. Never queue a stale notification across pause, unload or zoning.
        if not host.present() or probe(true)~="ready" then return false end
        recent[event]=now
        local ok=pcall(mq.cmd,"/sentinel notify lifeline "..event.." "..prefs.style.." "..subject)
        if not ok then connection="unavailable" end
        return ok
    end
    function a.action(action,value)
        if action=="view" then return {prefs=prefs,status=probe(false)} end
        if action=="save" and type(value)=="table" and styles[value.style] then
            local settings=preferences(value)
            if not host.saveAlerts(settings) then return false end
            prefs=settings
            a.reset()
            return true
        end
        if action=="test" then return a.emit("test") end
        return false
    end
    return a
end
