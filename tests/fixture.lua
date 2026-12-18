-- Only the offline viewer imports this fixture. No server or social APIs are used.
local engine = dofile("lib/engine.lua")
engine.presets = dofile("lib/presets.lua")
engine.comms = dofile("lib/comms.lua")
return function(mode)
    -- Simulate only the clicks leading to a review in the offline demo.
    local clicks=({["compact-swap"]={"Swap to target"},["compact-delay"]={"Delay","+0.1 s"}})[mode]
    if clicks then
        mode="compact"
        local button=ui.Button
        ui.Button=function(label,...)
            local pressed=button(label,...)
            if label~=clicks[1] then return pressed end
            table.remove(clicks,1)
            if #clicks==0 then ui.Button=button end
            return true
        end
    end
    local time = 0
    local function forbidden() error("No game actions in the preview") end
    local sent={}
    local function fake(who)
        return {me=who,preview=true,now=function() return time end,epoch=function() return 1234567890 end,
            present=function() return true end,canSend=function() return true end,
            save=forbidden,cast=forbidden,send=forbidden,
            ucsStatus=function() return "ready" end,
            sendUcs=function(line) sent[#sent+1]=line return true end}
    end
    local host=fake(mode=="review" and "Nysera" or "Liora")
    local controls=({tank="Tank",delay="Delay",permissions="Permissions"})[mode]
    local continuous=controls or mode=="sync" or mode=="review" or mode=="continuous" or mode=="compact" or mode=="full"
    local split=mode=="team" or mode=="continuous" or mode=="plan" or mode=="macros"
    if split then host.ucsAudience="LLRaid12345678" end
    local e = engine.new(host, {
        style="Timed CCH",target="Thorne",spell="Complete Heal",order="Liora, Aldren, Nysera, Caelis, Mira",
        preset=continuous and "No downtime CCH" or "Even CCH",
        interval=3,channel=mode=="review" and "@HealTeam" or "Raid",backup="Brom",groups="Elowen   /   Group 3",other="Torvik   /   Cures & spot heals",
        compact=mode=="compact",follow=true,internal=split,manual=split and "Aldren" or ""
    })
    e.roster={}
    for i,who in ipairs({"Liora","Aldren","Nysera","Caelis","Mira","Brom"}) do
        e.roster[who:lower()] = {name=who,mana=({94,87,76,92,68,98})[i],present=true}
    end
    e.current="Thorne"
    e.gems={"Complete Heal","Greater Healing"}
    e.alerts=function(action)
        assert(action=="view")
        return {status="ready",prefs={enabled=true,turn=true,timing=true,support=true,coordination=false,sync=true,style="chime"}}
    end
    e.preset=engine.presets.apply
    host.loadLibrary=function()
        return {["Citadel raid"]=engine.presets.apply(e.config,"No downtime CCH"),
            ["Training run"]=engine.presets.apply(e.config,"Even CCH")}
    end
    host.saveLibrary=forbidden
    local library=dofile("lib/library.lua")(engine,host)
    e.library=library.action
    if controls or mode=="full" or mode=="compact" or mode=="sync" or mode=="review" then
        for _,who in ipairs({"Thorne","Vera","Marek"}) do
            e.roster[who:lower()]={name=who,present=true,mana=-1}
        end
        e.current="Vera"
        host.ucsEnabled,host.ucsCustom,host.ucsMode=true,true,"Auto raid"
        host.ucsLeader,host.ucsAudience,host.ucsScope="liora","LLRaid"..engine.tag("liora"),"offline"
        host.ucsStatus=function() return "ready" end
        host.raidMember=function(name) return (e.roster[name:lower()] or {}).name end
        host.raidTank=host.raidMember
        host.currentTarget=function() return e.current end
        host.raidLeader=function() return host.ucsLeader end
        host.raidDead=function() return false end
        local connect=dofile("lib/sync.lua")
        local sync=connect(engine,host,e,library,dofile("lib/control.lua"))
        e.sync=sync.action
        local leader=sync
        if mode=="review" then
            local other=fake("Liora")
            local plan=engine.presets.apply(e.config,"No downtime CCH")
            leader=connect(engine,other,engine.new(other,plan))
        end
        local v=leader.action("view")
        assert(leader.action("send","Hidden UCS",v.id))
        for _=1,leader.action("view").queued do leader.pulse() time=time+1500 end
        if mode=="review" then
            for _,body in ipairs(sent) do sync.receive("Liora","Hidden UCS",body) end
            assert(e.sync("view").offer)
        else
            for who,status in pairs({Aldren="Ready",Nysera="Accepted",Mira="Declined",Brom="Ready"}) do
                sync.receive(who,"Hidden UCS","SY1 A Liora 1234567890 "..v.id.." "..status)
            end
        end
        if controls then
            assert(e.sync("permissions",e.sync("live").token,{access="Delegates",delegates="Mira, Aldren",
                allowTank=true,allowDelay=true,failover=true}))
            if mode=="tank" or mode=="delay" then
                assert(e.sync("adjust",e.sync("live").token,{field="target",value="Marek"}))
                assert(e.sync("adjust",e.sync("live").token,{field="delay",value=2.8}))
            end
        end
    end
    if mode=="spot" then
        local config = e.config
        config.style,config.channel,config.spell,config.compact="Spot heal","Silent","Greater Healing",true
        e = engine.new({me="Liora",preview=true,now=function() return time end,
            present=function() return false end, save=forbidden,cast=forbidden,send=forbidden},config)
        e.current="Thorne"
    elseif mode=="full" or mode=="compact" then
        -- Start the preview through the same check as a raid, with synthetic peers.
        local request,mira,miraHost
        host.send=function(line) request=assert(line:match("^/rsay (.+)$")) return true end
        e.act("run")
        local id=e.snapshot().check.id
        for _,name in ipairs({"Aldren","Nysera","Caelis","Mira","Brom"}) do
            local h=fake(name)
            h.send=function(line)
                e.receive(name,"Tell next",assert(line:match("^/tell Liora (.+)$")))
                return true
            end
            local peer=engine.new(h,e.config)
            if name=="Mira" then mira,miraHost=peer,h end
            peer.receive("Liora","Raid",request)
            peer.act("reply",id,"Ready")
        end
        e.act("begin",id)
        assert(e.snapshot().mode=="Running")
        host.send=forbidden
        -- During a shared rotation, only Mira can change her availability.
        mira.receive("Liora","Raid",request)
        miraHost.send=function(line)
            e.receive("Mira","Raid",assert(line:match("^/rsay (.+)$")))
            return true
        end
        mira.act("status","Mira","Break")
        assert(e.snapshot().status.Mira=="Break")
    end
    time=time+1200
    local snapshot=e.snapshot
    e.snapshot=function()
        local s=snapshot()
        if mode=="hotkeys" then s.initialTab="Hotbuttons" end
        if mode=="alerts" then s.initialTab="Alerts" end
        if controls then s.initialTab,s.initialLive="Live",controls end
        s.libraryRevision=library.revision
        s.initialStep=({setup=1,team=2,continuous=3,plan=4,presets=5,macros=6})[mode]
        if s.initialStep then s.initialTab="Setup" end
        if mode=="sync" or mode=="review" then s.initialTab="Sync" end
        return s
    end
    return e
end
