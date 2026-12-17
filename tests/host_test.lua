-- Run from the repository root. Only the add-on source is read, all client effects are recorded.
local engine = dofile("lifeline/engine.lua")
engine.presets = dofile("lifeline/presets.lua")
local social = dofile("lifeline/ui/modern/lib/social.lua")
local count = 0
local function test(title, check)
    local ok, err = pcall(check)
    assert(ok, title .. " / " .. tostring(err))
    count = count + 1
    print("ok", title)
end

local function clientFixture()
    local p = {name="Liora", in_zone=true, zone_id=3, spawn_id=17, target_id=20, cur_hp=90,
        cur_mana=3, max_mana=4, casting_spell_id=0, in_raid=true, in_group=false}
    local f = {player=p, world="Test", commands={}, events={}, ui={}, ms=1000, spell="Complete Heal",
        gem=4, beneficial=true, ready=true, id=42, targetType="PC", targetName="Thorne"}
    local client = {RAID_PRESENT=1}
    function client.player() return p end
    function client.server() return {world=f.world} end
    function client.spell(id)
        assert(id==123)
        return {cast_time=9999,recovery_time=2400,recast_time=3000}
    end
    function client.raid()
        return {active=true, name={"Aldren"}, pct_mana={-1}, group={3}, flags={0}}
    end
    function client.eqstr(id, who, language, message)
        if id==6723 then return who.." tells "..language..", '"..message.."'" end
        assert(language == "")
        return who .. " channel " .. id .. " " .. message
    end
    function client.ui_function(name, fn) f.ui[name] = fn end
    function client.menu(_, cmd) assert(cmd == "/lifeline") end
    local mq = {configDir="config", TLO={Me={}, Target={}}}
    function mq.TLO.Plugin(key)
        assert(key=="sentinel")
        return {IsLoaded=function() return f.loaded==true end}
    end
    mq.TLO.SentinelNotify={Status=function() return f.service end}
    function mq.gettime() return f.ms end
    function mq.cmd(line)
        f.commands[#f.commands+1] = line
        if line:match("^/target ") and not f.refuse then
            p.target_id = tonumber(line:match("^/target id (%d+)$"))
            if f.onTarget then f.onTarget() end
        end
    end
    function mq.TLO.Me.NumGems() return 5 end
    function mq.TLO.Me.Gem(key)
        if type(key) == "string" then return function() return f.gem end end
        return {Beneficial=function() return key == f.gem and f.beneficial end,
            TargetType=function() return f.spellTarget or "Single" end, ID=function() return 123 end,
            Name=function() return f.spell end}
    end
    function mq.TLO.Me.SpellReady(key) return function() return key == f.gem and f.ready end end
    function mq.TLO.Spawn(query)
        assert(query == "pc targetable =Thorne")
        return {ID=function() return f.id end}
    end
    function mq.TLO.Target.ID() return f.observed or p.target_id end
    function mq.TLO.Target.Type() return f.targetType end
    function mq.TLO.Target.CleanName() return f.targetName end
    function mq.event(name, pattern, fn)
        assert(pattern:find("#1#",1,true) and (pattern:find("[LL #2#",1,true) or pattern:find("[LL #3#",1,true)))
        f.events[name] = fn
    end
    function mq.bind(name, fn) assert(name == "/lifeline") f.command = fn end
    function mq.doevents() end
    function mq.flushevents() end
    function mq.delay(ms) coroutine.yield(ms) end
    local files = {}
    function mq.pickle(file, data)
        assert(not f.writeError, "Save refused")
        f.file, f.data = file, data
        files[file] = data
    end
    local modules = {engine=engine, mq=mq, hailstone=client, presets=engine.presets,
        sync=dofile("lifeline/sync.lua"), alerts=dofile("lifeline/alerts.lua"), library=dofile("lifeline/library.lua")}
    local env = setmetatable({
        print=function() end,
        dofile=function(file)
            if f.readError then error("Syntax error in settings",0) end
            if not files[file] then error("cannot open "..file,0) end
            return files[file]
        end,
        require=function(name) return assert(modules[name],name) end
    }, {__index=_G})
    modules.host = assert(loadfile("lifeline/host.lua","t",env))()
    f.host = modules.host(mq,client,engine)
    function f.start()
        local co = coroutine.create(assert(loadfile("lifeline/init.lua","t",env)))
        function f.step(ms)
            f.ms = f.ms + ms
            local ok, wait = coroutine.resume(co)
            assert(ok,wait)
            assert(wait > 0)
        end
        f.step(0)
    end
    return f
end

test("identity and spell checks run before targeting", function()
    for _, change in ipairs({
        {name="Mira"}, {spawn_id=0}, {in_zone=false}, {cur_hp=0}, {casting_spell_id=72}
    }) do
        local f = clientFixture()
        for k,v in pairs(change) do f.player[k] = v end
        assert(not f.host.cast("Complete Heal","tank","Thorne") and #f.commands == 0)
    end
    for _, change in ipairs({
        {gem=false}, {gem="4"}, {gem=0}, {gem=13}, {beneficial=false}, {ready=false},
        {spell="Complete Heal Rk. II"}, {id=0}
    }) do
        local f = clientFixture()
        for k,v in pairs(change) do f[k] = v end
        assert(not f.host.cast("Complete Heal","tank","Thorne") and #f.commands == 0)
    end
end)

test("a refused, changed or mismatched target prevents the cast", function()
    for _, change in ipairs({
        {refuse=true}, {observed=40}, {targetType="NPC"}, {targetName="Thornette"}
    }) do
        local f = clientFixture()
        for k,v in pairs(change) do f[k] = v end
        assert(not f.host.cast("Complete Heal","tank","Thorne"))
        assert(#f.commands == 1 and f.commands[1] == "/target id 42")
    end
    local f = clientFixture()
    function f.onTarget() f.player.in_zone = false end
    assert(not f.host.cast("Complete Heal","tank","Thorne") and #f.commands == 1)
end)

test("tank, current PC and group casts use exactly the memorized gem", function()
    local f = clientFixture()
    assert(f.host.cast("complete heal","tank","Thorne"))
    assert(f.host.cast("Complete Heal","tank","Thorne"))
    assert(f.host.cast("Complete Heal","current"))
    f.targetType = "NPC"
    assert(not f.host.cast("Complete Heal","current"))
    f.player.target_id = 0
    assert(not f.host.cast("Complete Heal","current"))
    assert(not f.host.cast("Complete Heal","group"))
    assert(not f.host.cast("Complete Heal","unknown"))
    f.spellTarget, f.spell = "Group v2", "Group Remedy"
    assert(not f.host.cast("Group Remedy","tank","Thorne"))
    assert(f.host.cast("Group Remedy","group"))
    assert(table.concat(f.commands,",") == "/target id 42,/cast 4,/cast 4,/cast 4,/cast 4")
end)

test("config isolation, permission failures and live roster fields", function()
    local f = clientFixture()
    local cfg = engine.defaults("Liora")
    assert(not f.host.load() and f.host.save(cfg))
    assert(f.host.load().spell == cfg.spell)
    f.data.world = "Elsewhere"
    assert(not f.host.load())
    f.data.world, f.data.character = "Test", "Mira"
    assert(not f.host.load())
    f.writeError = true
    assert(not f.host.save(cfg))
    local state = {}
    f.host.refresh(state)
    assert(state.roster.liora.mana == 75 and not state.roster.aldren.present)
    assert(state.roster.aldren.mana == -1 and state.roster.aldren.group == 3)
    assert(#state.gems == 1 and state.gems[1] == f.spell)
    assert(f.host.canSend("Raid") and not f.host.canSend("Group") and #f.commands == 0)
end)

test("named presets persist across script reloads without replacing plans or changing an active turn",function()
    local f=clientFixture()
    f.start()
    local c=engine.defaults("Liora")
    c.target,c.order="Thorne","Aldren, Liora"
    assert(f.ui.act("save",c))
    f.ui.act("run")
    local active=f.ui.snapshot()
    assert(active.mode=="Running" and active.libraryRevision==0)
    c.target,c.groups="Wren","Mira on group 3"
    assert(f.ui.library("create","Raid A",c).ok)
    assert(f.file:find("/presets-",1,true) and f.data.presets["Raid A"].target=="Wren")
    assert(f.host.load().target=="Thorne" and f.host.loadLibrary()["Raid A"].groups==c.groups)
    local draft=f.ui.library("load","Raid A")
    assert(draft.ok and draft.config.target=="Wren" and draft.revision==1)
    local s=f.ui.snapshot()
    assert(s.libraryRevision==1 and s.revision==active.revision and s.mode==active.mode)
    assert(s.left==active.left and s.token==active.token and s.config.target=="Thorne")
    f.start()
    assert(f.ui.snapshot().config.target=="Thorne")
    assert(f.ui.library("load","raid a").config.target=="Wren" and #f.commands==0)
end)

test("preset writes require the original character, world, zone and a successful atomic save",function()
    local f=clientFixture()
    f.start()
    local c=engine.defaults("Liora")
    c.target,c.order="Thorne","Liora, Aldren"
    assert(f.ui.library("create","Sunday",c).ok)
    f.world="Elsewhere"
    assert(not f.ui.library("delete","Sunday").ok)
    f.world,f.player.name="Test","Mira"
    assert(not f.ui.library("delete","Sunday").ok)
    f.player.name,f.player.in_zone="Liora",false
    assert(not f.ui.library("delete","Sunday").ok)
    f.player.in_zone,f.writeError=true,true
    assert(not f.ui.library("delete","Sunday").ok)
    assert(f.ui.snapshot().libraryRevision==1 and f.host.loadLibrary().Sunday)
    assert(not f.ui.snapshot().configured and #f.commands==0)
    f.data.world="Elsewhere"
    assert(not f.host.loadLibrary())
    f.data.world,f.data.character="Test","Mira"
    assert(not f.host.loadLibrary())
    f.data.character,f.readError="Liora",true
    assert(not f.host.loadLibrary())
end)

test("real entry point only casts on a reviewed player command", function()
    local f = clientFixture()
    f.start()
    local c = engine.defaults("Liora")
    c.order, c.target, c.follow = "Aldren, Liora, Mira", "Thorne", true
    assert(f.ui.act("save", c))
    f.command("compact")
    assert(f.ui.snapshot().compact)
    f.command("full")
    local d = f.ui.draft("heal")
    assert(d.chat:find("Mira next"))
    f.ui.act("run")
    f.command("heal",d.token) -- off turn
    local body = engine.new({me="Aldren"},c).draft("heal").chat:match("%[LL (.+)$")
    f.events.Lifeline1414("", "Aldren", body)
    assert(f.ui.snapshot().active == "Aldren")
    f.events.Lifeline5112("", "Aldren", body)
    assert(f.ui.snapshot().turn)
    f.step(10000)
    f.command("heal")
    f.command("heal","stale")
    assert(f.ui.snapshot().mode == "Missed" and #f.commands == 0)
    f.command(d.line:match("^/lifeline (%w+) (%w+)$"))
    assert(#f.commands == 3 and f.commands[1] == "/target id 42" and f.commands[2] == "/cast 4")
    assert(f.commands[3] == d.chat)
    f.step(60000)
    f.player.in_zone = false
    f.step(100)
    assert(f.ui.snapshot().mode == "Stopped" and #f.commands == 3)
end)

test("alert settings are scoped to character and world, separate from plans, and survive plugin reload",function()
    local f=clientFixture()
    f.start()
    f.command("alerts")
    assert(f.ui.snapshot().openAlerts==1 and not f.ui.snapshot().configured)
    assert(f.ui.alerts("view").status=="absent")
    assert(f.ui.alerts("save",{enabled=true,style="chime"}))
    assert(f.file:find("/alerts-",1,true) and f.host.loadAlerts().enabled and not f.host.load())
    f.data.character="Other"
    assert(not f.host.loadAlerts())
    f.data.character,f.data.world="Liora","Elsewhere"
    assert(not f.host.loadAlerts())
    local c=engine.defaults("Liora")
    c.target,c.order="Thorne","Liora, Aldren"
    assert(f.ui.act("save",c) and not f.data.plan.alerts)
    f.ui.act("run")
    assert(#f.commands==0)
    f.loaded,f.service=true,"v1:ready"
    f.step(2100)
    assert(f.commands[1]=="/sentinel notify lifeline due chime Thorne")
    f.loaded=false
    f.step(1200)
    assert(f.ui.snapshot().mode=="Missed" and #f.commands==1)
    f.loaded=true
    f.step(1200)
    assert(#f.commands==1)
    assert(f.ui.alerts("test") and f.commands[2]=="/sentinel notify lifeline test chime -")
end)

test("script entry resolves local channel numbers, raw gem times and incoming channel calls",function()
    local f=clientFixture()
    f.start()
    f.command("sync")
    assert(f.ui.snapshot().openSync==1 and not f.ui.snapshot().configured)
    local c=engine.defaults("Liora")
    c.target,c.channel,c.order,c.follow="Thorne","@Cleric_Room","Aldren, Liora",true
    local preset=f.ui.preset(c,"No downtime CCH")
    local timing=f.ui.timing(c.spell)
    assert(timing.cast==9.999 and timing.recovery==2.4 and timing.recast==3)
    assert(f.ui.schedule(preset).cycle==12.5)
    assert(f.ui.act("save",preset) and f.ui.snapshot().lookup==c.channel)
    f.ui.act("run")
    local lead=engine.new({me="Aldren"},preset)
    local call=lead.draft("heal").chat:match("%[LL (.+)$")
    f.events.Lifeline6723("","Aldren","Other:2",call)
    assert(not f.ui.snapshot().turn)
    f.events.Lifeline6723("","Aldren","Cleric_room:4",call)
    assert(f.ui.snapshot().turn and #f.commands==0)
    local token=f.ui.snapshot().token
    f.ui.act("heal",token)
    f.ui.room(c.channel,11)
    f.ui.act("heal",token)
    f.ui.room(c.channel,4)
    f.step(301)
    assert(f.ui.snapshot().lookup==c.channel)
    f.ui.act("heal",token)
    assert(#f.commands==0)
    f.ui.room(c.channel,2)
    f.command("heal",token)
    assert(#f.commands==3 and f.commands[2]=="/cast 4" and f.commands[3]:match("^/2 "))
end)

test("a joined channel offer through the actual listener only replies on acceptance",function()
    local f=clientFixture()
    f.start()
    local c=engine.defaults("Aldren")
    c.target,c.order,c.channel="Thorne","Aldren, Liora","@Cleric_Room"
    local h={me="Aldren",now=function() return 0 end,present=function() return true end,
        canSend=function() return true end,
        send=function(line)
            assert(line:match("^/1 "))
            f.events.Lifeline6723("","Aldren","Healers:5",line:match("%[LL (.+)$"))
        end}
    local leader=dofile("lifeline/sync.lua")(engine,h,engine.new(h,c))
    assert(leader.action("send","/1 Healers",leader.action("view").id))
    leader.action("channel","/1 Healers")
    local item=assert(f.ui.sync("view").offer)
    assert(item.route=="/5 Healers" and item.config.channel==c.channel and not f.data and #f.commands==0)
    assert(f.ui.sync("accept",item.ticket,true))
    assert(f.data.plan.follow and #f.commands==1 and f.commands[1]:match("^/tell Aldren "))
    leader.receive("Liora","Tells",f.commands[1]:match("%[LL .+$"))
    assert(leader.action("view").rows[2].status=="Accepted")
    assert(f.ui.sync("ready",item.ticket))
    leader.receive("Liora","Tells",f.commands[2]:match("%[LL .+$"))
    assert(leader.action("view").rows[2].status=="Ready")
    f.step(60000)
    assert(#f.commands==2)
end)

local function socialFixture()
    local api = {socials={}, luasocials={}, cursor={}, free=0, slots={}, writes=0, pickups=0}
    function api.socials.Free() return api.free end
    function api.luasocials.Get(n) return api.slots[n] end
    function api.luasocials.Set(n, item)
        assert(not api.slots[n])
        api.writes = api.writes + 1
        if not api.refuse then api.slots[n] = item return true end
    end
    function api.cursor.HoldingButton() return api.held end
    function api.cursor.Attachment() return api.item end
    function api.socials.ToCursor(n)
        api.pickups = api.pickups + 1
        if not api.refuse then api.placed = n return true end
    end
    local draft = {label="LL Heal Thorne",line="/lifeline heal b2913110"}
    return api, draft
end

test("an empty slot must still be the exact one reviewed", function()
    local a, d = socialFixture()
    a.free = nil
    assert(not social.review(a,d))
    a.free = 119
    local r = assert(social.review(a,d))
    assert(not social.save(a,r,nil))
    assert(not social.save(a,r,{line=d.line,label="Changed"}))
    assert(not social.save(a,r,{line="/lifeline skip abc",label=d.label}))
    a.free = 3
    assert(not social.save(a,r,d))
    a.free, a.slots[119] = 119, {name="Occupied"}
    assert(not social.review(a,d) and not social.save(a,r,d))
    assert(a.writes == 0 and a.slots[119].name == "Occupied")
    a.slots[119], a.refuse = nil, true
    assert(not social.save(a,r,d) and a.writes == 1 and a.pickups == 0)
end)

test("manual pickup preserves cursor contents and refuses edited socials", function()
    local a, d = socialFixture()
    local r = assert(social.review(a,d))
    assert(r.slot == 0 and a.writes == 0)
    assert(social.save(a,r,d) and a.pickups == 0)
    local item = a.slots[0]
    assert(item.name == d.label and item.press == "" and item.face == "")
    assert(item.lines[1] == d.line and #item.lines == 1)
    a.held = true
    social.pickup(a,r)
    a.held, a.item = false, {}
    social.pickup(a,r)
    a.item, a.slots[0] = nil, nil
    social.pickup(a,r)
    a.slots[0], item.lua = item, true
    social.pickup(a,r)
    item.lua, item.lines[5] = false, "/say unrelated"
    social.pickup(a,r)
    item.lines[5], item.lines[1] = "", "/lifeline skip 123"
    social.pickup(a,r)
    assert(a.pickups == 0)
    item.lines[1], a.refuse = d.line, true
    social.pickup(a,r)
    assert(a.pickups == 1 and not a.placed)
    a.refuse = false
    social.pickup(a,r)
    assert(a.placed == 0 and a.writes == 1)
end)

print(count .. " host checks passed")
