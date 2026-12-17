-- Only the offline viewer imports this fixture. No server or social APIs are used.
local engine = dofile("lib/engine.lua")
engine.presets = dofile("lib/presets.lua")
return function(mode)
    local time = 0
    local function forbidden() error("No game actions in the preview") end
    local sent={}
    local function fake(who)
        return {me=who,preview=true,now=function() return time end,epoch=function() return 1234567890 end,
            present=function() return true end,canSend=function() return true end,
            save=forbidden,cast=forbidden,send=function(line)
                assert(line:find("[LL SY1]",1,true))
                sent[#sent+1]=line:match("(%[LL .+)$")
                return true
            end}
    end
    local host=fake(mode=="review" and "Nysera" or "Liora")
    local continuous=mode=="sync" or mode=="review" or mode=="continuous" or mode=="compact" or mode=="full"
    local e = engine.new(host, {
        style="Timed CCH",target="Thorne",spell="Complete Heal",order="Liora, Aldren, Nysera, Caelis, Mira",
        preset=continuous and "No downtime CCH" or "Even CCH",
        interval=3,channel=continuous and "@HealTeam" or "Raid",backup="Brom",groups="Elowen   /   Group 3",other="Torvik   /   Cures & spot heals",
        compact=mode=="compact",follow=true
    })
    e.roster={}
    for i,who in ipairs({"Liora","Aldren","Nysera","Caelis","Mira","Brom"}) do
        e.roster[who:lower()] = {name=who,mana=({94,87,76,92,68,98})[i],present=true}
    end
    e.current="Thorne"
    e.gems={"Complete Heal","Greater Healing"}
    e.alerts=function(action)
        assert(action=="view")
        return {status="ready",prefs={enabled=true,turn=true,timing=true,support=true,sync=true,style="chime"}}
    end
    e.preset=engine.presets.apply
    e.schedule=function(c)
        local p=assert(engine.parse(c,host.me))
        return {gap=p.gaps[1],cycle=p.cycle,count=#p.order}
    end
    if mode=="sync" or mode=="review" then
        local connect=dofile("lib/sync.lua")
        local sync=connect(engine,host,e)
        e.sync=sync.action
        local leader=sync
        if mode=="review" then
            local other=fake("Liora")
            local plan=engine.presets.apply(e.config,"No downtime CCH")
            leader=connect(engine,other,engine.new(other,plan))
        end
        local v=leader.action("view")
        assert(leader.action("send","Tells",v.id))
        for _=1,leader.action("view").queued do leader.pulse() time=time+1500 end
        if mode=="review" then
            for _,body in ipairs(sent) do sync.receive("Liora","Tells",body) end
            assert(e.sync("view").offer)
        else
            for who,status in pairs({Aldren="Ready",Nysera="Accepted",Mira="Declined",Brom="Ready"}) do
                sync.receive(who,"Tells","[LL SY1] A Liora 1234567890 "..v.id.." "..status)
            end
        end
    end
    if mode=="spot" then
        local config = e.config
        config.style,config.channel,config.spell,config.compact="Spot heal","Silent","Greater Healing",true
        e = engine.new({me="Liora",preview=true,now=function() return time end,
            present=function() return false end, save=forbidden,cast=forbidden,send=forbidden},config)
        e.current="Thorne"
    else
        e.act("run")
        if mode=="full" or mode=="compact" then e.act("status","Mira","Break") end
    end
    time=time+1200
    local snapshot=e.snapshot
    e.snapshot=function()
        local s=snapshot()
        if mode=="hotkeys" then s.initialTab="Hotbuttons" end
        if mode=="alerts" then s.initialTab="Alerts" end
        if mode=="setup" or mode=="continuous" then s.initialTab="Setup" end
        if mode=="sync" or mode=="review" then s.initialTab="Sync" end
        return s
    end
    return e
end
