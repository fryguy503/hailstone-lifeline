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

local function clientFixture(name)
    local p = {name=name or "Liora", in_zone=true, zone_id=3, spawn_id=17, target_id=20, cur_hp=90,
        cur_mana=3, max_mana=4, casting_spell_id=0, in_raid=true, in_group=false}
    local f = {player=p, world="Test", commands={}, events={}, patterns={}, ui={}, ms=1000, spell="Complete Heal",
        gem=4, beneficial=true, ready=true, id=42, targetType="PC", targetName="Thorne"}
    local client = {RAID_PRESENT=1}
    function f.addUcs(status)
        client.ucs_channel=nil
        f.ucs,f.frames=status,{}
        function client.ucs_status() return f.ucs end
        function client.ucs_subscribe(topic,handler)
            assert(topic=="lifeline" and (handler==nil or type(handler)=="function"))
            if f.noEvents then error("Events unavailable") end
            f.listener=handler
            return true
        end
        function client.ucs_send(topic,payload)
            assert(topic=="lifeline" and f.listener and f.ucs=="ready")
            assert(#payload<=180 and payload:match("^[ -~]+$") and not payload:find("Private"))
            if f.refused then return false,"Rate limited" end
            f.frames[#f.frames+1]=payload
            return true
        end
    end
    function f.addCustom(status)
        f.addUcs(status or "ready")
        f.leader=1
        function client.ucs_channel(name,joinedOnly)
            assert(not f.listener and type(joinedOnly)=="boolean")
            assert(engine.validRoom(name))
            if f.rejectChannel then return false,"unavailable" end
            f.selected,f.joinedOnly=name,joinedOnly
            return true
        end
    end
    function client.player() return p end
    function client.server() return {world=f.world,host=f.login} end
    function client.spell(id)
        assert(id==123)
        return {cast_time=9999,recovery_time=2400,recast_time=3000}
    end
    function client.raid()
        if f.leader then
            return {active=p.in_raid, leader=f.leader, name=f.names or {"Aldren","Liora","Mira"},
                pct_mana={-1,-1,-1}, group={3,3,3}, flags={0,0,f.tankHere and 1 or 0},spawn_id={0,0,f.tankHere and 42 or 0}}
        end
        return {active=p.in_raid, name={"Aldren"}, pct_mana={-1}, group={3}, flags={0}}
    end
    function client.spawn(id)
        if f.tankHere and id==42 then
            return {id=id,name="Mira",incarnation=1,owner=0,npc=false,mercenary=false,corpse=false}
        end
    end
    function client.eqstr(id, who, language, message)
        if id==6723 then return who.." tells "..language..", '"..message.."'" end
        assert(language == "")
        if id==1414 then return who.." tells the group, '"..message.."'" end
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
    function mq.TLO.Me.Dead() return f.dead end
    function mq.TLO.Me.Gem(key)
        if type(key) == "string" then return function() return f.gem end end
        return {Beneficial=function() return key == f.gem and f.beneficial end,
            TargetType=function() return f.spellTarget or "Single" end, ID=function() return 123 end,
            Name=function() return f.spell end}
    end
    function mq.TLO.Me.SpellReady(key) return function() return key == f.gem and f.ready end end
    function mq.TLO.Spawn(query)
        assert(query == "pc targetable =Thorne" or f.tankHere and query=="pc targetable =Mira")
        return {ID=function() return f.id end}
    end
    function mq.TLO.Target.ID() return f.observed or p.target_id end
    function mq.TLO.Target.Type() return f.targetType end
    function mq.TLO.Target.CleanName() return f.targetName end
    function mq.event(name, pattern, fn)
        assert(pattern:find("#1#",1,true) and pattern:find("#2#",1,true))
        assert(not f.events[name])
        f.patterns[name]=pattern
        f.events[name] = fn
    end
    function mq.unevent(name)
        f.patterns[name],f.events[name]=nil,nil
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
        comms=dofile("lifeline/comms.lua"),
        raid=dofile("lifeline/raid.lua"), control=dofile("lifeline/control.lua"),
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
    local connect = assert(loadfile("lifeline/host.lua","t",env))()
    function modules.host(...)
        local host = connect(...)
        function host.epoch() return 1800000000 + f.ms // 1000 end
        return host
    end
    f.host = modules.host(mq,client,engine)
    function f.start()
        f.events, f.patterns, f.listener = {}, {}, nil
        f.selected,f.joinedOnly=nil,nil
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

-- Deliver the actual outgoing line through a different script's registered listener.
-- In split mode the notification and the control frame travel independently.
local function message(from,kind,line,visible)
    local s=from.ui.snapshot()
    local channel=s.config.channel
    local prefix=assert(({check="Ready check ",reply="Ready reply ",begin="Chain started ",
        heal="Healing ",cover="Cover ",skip="Skipping ",relay="Handoff for ",status="Availability ",
        sos="Extra heals needed on ",test="Lifeline test ",manual="LL "})[kind])
    if channel==engine.hidden or (s.config.internal and not visible) then
        local frame=assert(line or from.frames[#from.frames])
        assert(frame:find("C1 "..s.tag.." "..prefix,1,true)==1)
        return function(to,sender) to.listener(sender or from.player.name,frame,"lifeline") end
    end
    local room=engine.joined(channel)
    local route,id
    if kind=="reply" then route,id="/tell "..s.order[1],"1416"
    elseif room then route,id="/"..from.channelIndex,"6723"
    elseif channel=="Raid" then route,id="/rsay","5112"
    elseif channel=="Group" then route,id="/gsay","1414" end
    line=assert(line or from.commands[#from.commands])
    local start=route.." "..prefix
    assert(line:sub(1,#start)==start,line)
    local tail=line:sub(#start+1)
    return function(to,sender)
        local event="Lifeline"..id..kind
        local name=sender or from.player.name
        if id=="6723" then
            assert(to.patterns[event]:find(prefix.."#3#",1,true))
            to.events[event]("",name,room..":"..to.channelIndex,tail)
        else
            assert(to.patterns[event]:find(prefix.."#2#",1,true))
            to.events[event]("",name,tail)
        end
    end
end

-- Consume just the one expected check message, preserving the command and UCS
-- logs for separate assertions about targeting, casting and live mirrors.
local function checkAction(f,action,...)
    local c=f.ui.snapshot().config
    local hidden=c.channel==engine.hidden or c.internal
    local commands,frames=#f.commands,#(f.frames or {})
    f.ui.act(action,...)
    assert(#f.commands==commands+(hidden and 0 or 1))
    assert(#(f.frames or {})==frames+(hidden and 1 or 0))
    return message(f,action=="run" and "check" or action,table.remove(hidden and f.frames or f.commands))
end

local function readyCheck(lead,...)
    local followers={...}
    assert(lead.ui.snapshot().needsCheck)
    local check=checkAction(lead,"run")
    local pending=assert(lead.ui.snapshot().check)
    local id=pending.id
    assert(pending.owner and pending.count==1 and pending.total==#followers+1)
    for i,f in ipairs(followers) do
        check(f)
        local s=f.ui.snapshot()
        assert(s.needsCheck and s.check.id==id and not s.check.response and not pending.complete)
        assert(pending.replies[s.me]=="Waiting")
        local reply=checkAction(f,"reply",id,"Ready")
        reply(lead)
        reply(lead) -- duplicates cannot stand in for the next healer or backup
        pending=lead.ui.snapshot().check
        assert(pending.count==i+1 and pending.replies[s.me]=="Ready")
        assert(pending.complete==(i==#followers))
    end
    return id
end

local function launch(lead,...)
    local followers={...}
    local id=readyCheck(lead,...)
    local start=checkAction(lead,"begin",id)
    local s=lead.ui.snapshot()
    assert(not s.needsCheck and not s.check and s.mode==(s.relay and "Listening" or "Running"))
    for _,f in ipairs(followers) do
        start(f)
        s=f.ui.snapshot()
        assert(not s.needsCheck and not s.check)
        assert(s.mode==(s.me==s.config.backup and "Standby" or "Ready"))
    end
end

-- Give a single follower fixture an actual opener and the rest of its lane.
local function launchWithPeers(f)
    local s=f.ui.snapshot()
    local team={}
    for i,name in ipairs(s.order) do
        local member=f
        if name~=s.me then
            member=clientFixture(name)
            member.player.in_group=true
            member.start()
            assert(member.ui.act("save",s.config))
        end
        if engine.joined(s.config.channel) then
            member.channelIndex=i
            member.ui.room(s.config.channel,i)
        end
        team[i]=member
    end
    launch(table.unpack(team))
    local lead=team[1]
    lead.command("heal",lead.ui.draft("heal").token)
    return assert(lead.commands[#lead.commands]:match("^/%w+ Healing (.+)$"))
end

test("window visibility survives logins without a plan and stays local to each character and server", function()
    local f = clientFixture()
    f.start()
    assert(f.ui.snapshot().visible and not f.file)
    f.ui.act("close")
    assert(not f.ui.snapshot().visible)
    f.start()
    assert(not f.ui.snapshot().visible and not f.host.load())
    f.player.name = "Mira"
    f.start()
    assert(f.ui.snapshot().visible)
    f.player.name, f.login = "Liora", "Other"
    f.start()
    assert(f.ui.snapshot().visible)
    f.login = nil
    f.start()
    assert(not f.ui.snapshot().visible)
    for _,verb in ipairs({"", "full", "compact", "sync", "alerts"}) do
        f.command(verb)
        assert(f.ui.snapshot().visible)
        f.start()
        assert(f.ui.snapshot().visible)
        f.command()
        f.start()
        assert(not f.ui.snapshot().visible)
    end
end)

test("window changes leave the plan alone and failed saves do not trap the window", function()
    local f = clientFixture()
    f.start()
    local c = engine.defaults("Liora")
    c.target,c.order = "Thorne","Liora, Aldren"
    assert(f.ui.act("save",c))
    f.ui.act("close")
    f.player.zone_id = 9
    f.step(500)
    assert(not f.ui.snapshot().visible)
    f.writeError = true
    f.command("full")
    assert(f.ui.snapshot().visible and f.ui.snapshot().configured)
    f.writeError = false
    f.start()
    assert(not f.ui.snapshot().visible and f.host.load().target=="Thorne")
    f.data.visible = "false"
    f.start()
    assert(f.ui.snapshot().visible)
end)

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
    f.events.Lifeline5112heal("","Aldren",launchWithPeers(f))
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
    assert(f.ui.snapshot().config.target=="Thorne" and f.ui.snapshot().mode=="Ready")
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

test("group chat advances once for an opening handoff and tags the next call",function()
    local f=clientFixture()
    f.player.in_group=true
    f.start()
    local c=engine.defaults("Liora")
    c.target,c.order,c.channel,c.follow="Thorne","Aldren, Liora","Group",true
    assert(f.ui.act("save",c))
    assert(f.ui.snapshot().mode=="Ready")
    local tail=launchWithPeers(f)
    assert(f.patterns.Lifeline1414heal=="#1# tells the group, 'Healing #2#'")
    assert(f.patterns.Lifeline1414=="#1# tells the group, '[LL #2#'")
    assert(tail:match("^Thorne %- Liora next in 3%.0s %[%x+%-%d+%]$"))
    f.events.Lifeline1414heal("","Aldren","Thorne - Liora next in 3.0s")
    assert(not f.ui.snapshot().turn)
    f.events.Lifeline1414heal("","Aldren",tail)
    f.events.Lifeline1414heal("","Aldren",tail)
    assert(f.ui.snapshot().turn and #f.commands==0)
    local d=f.ui.draft("heal")
    f.command("heal",d.token)
    f.command("heal",d.token)
    assert(#f.commands==3 and f.commands[2]=="/cast 4")
    assert(f.commands[3]:match("^/gsay Healing Thorne %- Aldren next in 3%.0s %[%x+%-%d+%]$"))
    f.step(3000)
    f.events.Lifeline1414heal("","Aldren",tail)
    assert(not f.ui.snapshot().turn and #f.commands==3)
end)

test("private tell chains still accept plain calls and verified old calls without a ready check",function()
    local f=clientFixture()
    f.start()
    local c=engine.defaults("Liora")
    c.target,c.order,c.channel="Thorne","Aldren, Liora","Tell next"
    assert(f.ui.act("save",c) and not f.ui.snapshot().needsCheck)
    local tail="Thorne - Liora next in 3.0s"
    f.events.Lifeline1416heal("","Aldren",tail)
    assert(f.ui.snapshot().turn and #f.commands==0)
    f.command("heal",f.ui.draft("heal").token)
    assert(#f.commands==3 and f.commands[3]=="/tell Aldren Healing Thorne - Aldren next in 3.0s")
    f.step(3000)
    f.events.Lifeline1416("","Aldren",f.ui.snapshot().tag.."] Aldren Healing on "..tail)
    assert(f.ui.snapshot().turn and #f.commands==3)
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
    assert(f.ui.snapshot().mode=="Ready")
    local body=launchWithPeers(f)
    f.command("heal",d.token) -- off turn
    f.events.Lifeline1414heal("", "Aldren", body)
    assert(f.ui.snapshot().active == "Aldren")
    f.events.Lifeline5112heal("", "Aldren", body)
    assert(f.ui.snapshot().turn)
    f.step(10000)
    f.command("heal")
    f.command("heal","stale")
    assert(f.ui.snapshot().mode == "Missed" and #f.commands == 0)
    f.command(d.line:match("^/lifeline (%w+) (%w+)$"))
    assert(#f.commands == 3 and f.commands[1] == "/target id 42" and f.commands[2] == "/cast 4")
    assert(f.commands[3]:match("^/rsay Healing Thorne %- Mira next in 3%.0s %[%x+%-%d+%]$"))
    f.step(60000)
    f.player.in_zone = false
    f.step(100)
    assert(f.ui.snapshot().mode == "Stopped" and #f.commands == 3)
end)

local function rotation(channel,style,withBackup,internal)
    local team={clientFixture("Aldren"),clientFixture("Liora")}
    if withBackup then
        team[3]=clientFixture("Mira")
        team[3].spell,team[3].gem="Nature's Touch",2
    end
    for i,f in ipairs(team) do
        if channel==engine.hidden or internal then f.addCustom() end
        f.player.in_group=true
        f.start()
        local c=engine.defaults(f.player.name)
        c.target,c.order,c.channel,c.spell="Thorne","Aldren, Liora",channel,f.spell
        if internal then c.internal=true end
        if withBackup then c.backup="Mira" end
        if style then c.style=style end
        assert(f.ui.act("save",c))
        if engine.joined(channel) then
            f.channelIndex=i
            f.ui.room(channel,i)
        end
    end
    return table.unpack(team)
end

for channel,prefix in pairs({Group="/gsay ",Raid="/rsay ",["@Cleric_Room"]="/1 "}) do
    test("UCS coordinates the chain while "..channel.." carries code-free notifications",function()
        local lead,peer,backup=rotation(channel,nil,true,true)
        local team={lead,peer,backup}
        for _,f in ipairs(team) do
            assert(f.ui.snapshot().config.internal and f.host.load().internal)
            assert(f.ui.snapshot().ucs=="ready")
        end
        -- A visible line must not open a check, even if it contains a valid tag.
        local request=checkAction(lead,"run")
        local id=lead.ui.snapshot().check.id
        message(lead,"check",prefix.."Ready check on Thorne ["..id.."]",true)(peer)
        assert(not peer.ui.snapshot().check)
        for _,f in ipairs({peer,backup}) do
            request(f)
            checkAction(f,"reply",id,"Ready")(lead)
        end
        assert(lead.ui.snapshot().check.complete)
        local started=checkAction(lead,"begin",id)
        started(peer)
        started(backup)
        for _,f in ipairs(team) do assert(#f.commands==0 and #f.frames==0) end

        peer.ui.act("status","Liora","OOM")
        local oom=message(peer,"status")
        oom(lead)
        oom(backup)
        assert(lead.ui.snapshot().status.Liora=="OOM" and #peer.commands==0)
        peer.ui.act("status","Liora","Ready")
        local ready=message(peer,"status")
        ready(lead)
        ready(backup)
        assert(backup.ui.snapshot().status.Liora=="Ready" and #peer.commands==0)

        lead.command("heal",lead.ui.snapshot().token)
        assert(#lead.commands==3 and lead.commands[2]=="/cast 4" and #lead.frames==1)
        assert(lead.commands[3]==prefix.."Healing Thorne - Liora next in 3.0s")
        local visible=message(lead,"heal",nil,true)
        local tagged=message(lead,"heal",prefix..lead.frames[1]:sub(13),true)
        local hidden=message(lead,"heal")
        for _,f in ipairs({peer,backup}) do
            visible(f)
            tagged(f)
            assert(f.ui.snapshot().active=="Aldren")
            hidden(f)
            assert(f.ui.snapshot().active=="Liora")
        end
        peer.ui.act("cover","Liora","Thorne")
        local route=engine.joined(channel) and "/2 " or prefix
        assert(#peer.commands==1 and peer.commands[1]==route.."Cover request - Mira, heal Thorne for Liora")
        message(peer,"cover",nil,true)(backup)
        assert(not backup.ui.snapshot().pendingCover)
        local cover=message(peer,"cover")
        cover(lead)
        cover(backup)
        backup.ui.act("acceptCover",backup.ui.snapshot().pendingCover.id)
        route=engine.joined(channel) and "/3 " or prefix
        assert(#backup.commands==1 and backup.commands[1]==route.."Cover accepted by Mira")
        message(backup,"cover",nil,true)(peer)
        assert(peer.ui.snapshot().turn)
        local accepted=message(backup,"cover")
        accepted(peer)
        accepted(lead)
        assert(not peer.ui.snapshot().turn and backup.ui.snapshot().turn)
        backup.command("heal",backup.ui.snapshot().token)
        assert(#backup.commands==4 and backup.commands[3]=="/cast 2")
        assert(backup.commands[4]==route.."Healing Thorne - Aldren next in 3.0s")
        local replacement=message(backup,"heal")
        replacement(lead)
        replacement(peer)
        assert(lead.ui.snapshot().turn and backup.ui.snapshot().mode=="Standby")
        lead.command("sos",lead.ui.snapshot().token)
        assert(lead.commands[4]==prefix.."Extra heals needed on Thorne" and lead.ui.snapshot().turn)
        lead.command("skip",lead.ui.snapshot().token)
        assert(lead.commands[5]==prefix.."Skipping Thorne - Liora next in 3.0s")
        message(lead,"skip")(peer)
        assert(peer.ui.snapshot().turn)
    end)
end

for _,channel in ipairs({"Hidden UCS","Group","Raid","@Cleric_Room"}) do
    test("the pre-pull test validates all three clients on "..channel,function()
        local visible=channel~=engine.hidden
        local lead,peer,backup=rotation(channel,nil,true,visible)
        local team={lead,peer,backup}
        local function deliver(f)
            assert(#f.frames==1 and f.frames[1]:find("C1 "..f.ui.snapshot().tag.." Comms test ",1,true)==1)
            assert(#f.commands==(visible and 1 or 0))
            for _,to in ipairs(team) do
                if f~=to then
                    to.listener(f.player.name,f.frames[1],"lifeline")
                    if visible then message(f,"test",nil,true)(to) end
                end
            end
        end
        assert(lead.ui.snapshot().canTest and not peer.ui.snapshot().canTest)
        lead.ui.act("testComms",lead.ui.snapshot().token)
        deliver(lead)
        local id=lead.ui.snapshot().comms.id
        for _,f in ipairs({peer,backup}) do
            assert(f.ui.snapshot().comms.id==id and #f.frames==0 and #f.commands==0)
            f.ui.act("sendTest",id)
            deliver(f)
        end
        for _,f in ipairs({peer,backup}) do
            f.step(1500)
            assert(#f.frames==2 and f.frames[2]:find("C1 "..f.ui.snapshot().tag.." Comms report ",1,true)==1)
            lead.listener(f.player.name,f.frames[2],"lifeline")
        end
        local result=lead.ui.snapshot().comms
        assert(result.done and result.passed and #result.rows==3)
        for i,f in ipairs(team) do
            assert(result.rows[i].name==f.player.name and result.rows[i].ok)
            assert(#f.commands==(visible and 1 or 0))
            assert(f.ui.snapshot().needsCheck and not f.ui.snapshot().check)
            assert(f.ui.snapshot().active=="Aldren")
        end
        lead.ui.act("run")
        assert(not lead.ui.snapshot().comms and lead.ui.snapshot().check.count==1)
    end)
end

test("a pending communication report cannot follow a player into a different UCS room",function()
    local lead,peer=rotation("Group",nil,false,true)
    lead.ui.act("testComms",lead.ui.snapshot().token)
    peer.listener("Aldren",lead.frames[1],"lifeline")
    message(lead,"test",nil,true)(peer)
    peer.ui.act("sendTest",peer.ui.snapshot().comms.id)
    assert(#peer.frames==1 and #peer.commands==1)
    assert(peer.ui.sync("ucsAudience","Named",{name="OtherHealers",enabled=true}))
    peer.step(1500)
    peer.step(35000)
    assert(peer.selected=="OtherHealers" and not peer.ui.snapshot().comms)
    assert(#peer.frames==1 and #peer.commands==1)
end)

test("an unseen player notification fails a round even when the hidden link is healthy",function()
    local lead,peer,backup=rotation("Group",nil,true,true)
    lead.ui.act("testComms",lead.ui.snapshot().token)
    local id=lead.ui.snapshot().comms.id
    for _,f in ipairs({lead,peer,backup}) do
        if f~=lead then f.ui.act("sendTest",id) end
        for _,to in ipairs({lead,peer,backup}) do
            if f~=to then
                to.listener(f.player.name,f.frames[1],"lifeline")
                -- Only the druid misses the other cleric's group notification.
                if f~=peer or to~=backup then message(f,"test",nil,true)(to) end
            end
        end
    end
    for _,f in ipairs({peer,backup}) do
        f.step(1500)
        f.step(28600)
        assert(#f.frames==2 and #f.commands==1)
        lead.listener(f.player.name,f.frames[2],"lifeline")
    end
    lead.step(35500)
    local result=lead.ui.snapshot().comms
    assert(result.done and not result.passed and result.rows[1].ok and result.rows[2].ok)
    assert(not result.rows[3].ok and result.rows[3].detail:find("Liora",1,true))
    assert(lead.ui.snapshot().needsCheck and #lead.commands==1)
end)

for channel,prefix in pairs({Raid="/rsay ",Group="/gsay ",["@Cleric_Room"]="/1 "}) do
    test("the opener bridges an assigned macro healer to the hidden chain on "..channel,function()
        local lead,manual,third=rotation(channel,nil,true,true)
        local c=lead.ui.snapshot().config
        c.order,c.backup,c.manual="Aldren, Liora, Mira","","Liora"
        for _,f in ipairs({lead,third}) do assert(f.ui.act("save",c)) end
        local macros=lead.ui.snapshot().macros.Liora
        assert(macros.ready==prefix.."LL 2 Ready on Thorne")
        assert(macros.decline==prefix.."LL 2 Not ready on Thorne")
        assert(macros.heal==prefix.."LL 2 CH on Thorne - Mira next")
        assert(macros.skip==prefix.."LL 2 Skip on Thorne - Mira next")
        local function send(line,to,who)
            -- The macro player types the generated line on the same named room.
            manual.channelIndex=lead.channelIndex
            message(manual,"manual",line,true)(to,who)
        end
        lead.ui.act("run")
        local id=lead.ui.snapshot().check.id
        assert(#lead.frames==1 and #lead.commands==1)
        assert(lead.commands[1]:find(prefix.."Ready check on Thorne - ",1,true)==1)
        message(lead,"check")(third)
        checkAction(third,"reply",id,"Ready")(lead)
        send(macros.ready,lead,"Mira")
        assert(not lead.ui.snapshot().check.complete)
        lead.ui.act("manualReady",id,"Liora")
        assert(lead.ui.snapshot().check.complete)
        lead.ui.act("manualReady",id,"Liora")
        assert(not lead.ui.snapshot().check.complete)
        send(macros.ready,lead)
        assert(lead.ui.snapshot().check.complete)
        send(macros.decline,lead)
        assert(not lead.ui.snapshot().check.complete)
        lead.ui.act("manualReady",id,"Liora")
        assert(not lead.ui.snapshot().check.complete)
        send(macros.ready,lead)
        assert(lead.ui.snapshot().check.complete)
        lead.ui.act("beginHeal",id,lead.ui.snapshot().token)
        message(lead,"heal")(third)
        assert(lead.ui.snapshot().active=="Liora" and third.ui.snapshot().active=="Liora")
        local before,lines=#lead.frames,#lead.commands
        send(macros.heal,third)
        assert(not third.ui.snapshot().turn and #third.commands==0 and #third.frames==0)
        send(macros.heal,lead)
        assert(#lead.frames==before+1 and #lead.commands==lines)
        local forwarded=lead.frames[#lead.frames]
        assert(forwarded:find("C1 "..lead.ui.snapshot().tag.." Manual 2 ",1,true)==1)
        third.listener("Liora",forwarded,"lifeline")
        assert(not third.ui.snapshot().turn)
        third.listener("Aldren",forwarded,"lifeline")
        assert(third.ui.snapshot().turn and #third.commands==0)
        send(macros.heal,lead)
        assert(#lead.frames==before+1 and #lead.commands==lines)
    end)
end

for channel,prefix in pairs({Raid="/rsay ",Group="/gsay ",["@Cleric_Room"]="/1 "}) do
    test("a waiting slot can use custom visible calls for one check on "..channel,function()
        local lead,peer,third=rotation(channel,nil,true,true)
        for _,f in ipairs({lead,peer,third}) do
            local c=f.ui.snapshot().config
            c.order,c.backup="Aldren, Liora, Mira",""
            c.fmtReady,c.fmtDecline="Here {healer} {slot} for {tank}","Hold {slot} for {tank}"
            c.fmtHeal,c.fmtSkip="Cast {marker} on %T then {next}","Pass {slot} on {tank} to {next}"
            c.fmtIncoming,c.fmtNext="{marker} landing on %T {marker}","{slot} {next} you're on deck!"
            assert(f.ui.act("save",c))
        end
        local request=checkAction(lead,"run")
        local id=lead.ui.snapshot().check.id
        request(peer)
        request(third)
        checkAction(third,"reply",id,"Ready")(lead)
        local eligible=lead.ui.snapshot().check.canManual
        assert(eligible.Liora and not eligible.Aldren and not eligible.Mira)
        lead.ui.act("useManual",id,"Aldren")
        lead.ui.act("useManual",id,"Mira")
        lead.ui.act("useManual","expired","Liora")
        third.ui.act("useManual",id,"Liora")
        assert(#lead.commands+#lead.frames+#third.commands+#third.frames==0)

        lead.ui.act("useManual",id,"Liora")
        lead.ui.act("useManual",id,"Liora")
        local s=lead.ui.snapshot()
        local assignment="C1 "..s.tag.." Manual slot 2 ["..id.."]"
        assert(#lead.frames==1 and lead.frames[1]==assignment)
        assert(#lead.commands==1 and lead.commands[1]:find(prefix.."Liora, use manual calls for slot 2",1,true)==1)
        assert(not lead.commands[1]:find(id,1,true))
        assert(s.manual.Liora and s.manualNames=="Liora" and s.config.manual=="" and lead.host.load().manual=="")
        assert(s.check.replies.Liora=="Manual" and not s.check.complete and not s.check.canManual.Liora)
        third.listener("Liora",assignment,"lifeline")
        assert(not third.ui.snapshot().manual.Liora)
        for _,f in ipairs({peer,third}) do
            f.listener("Aldren",assignment,"lifeline")
            f.listener("Aldren",assignment,"lifeline")
            assert(f.ui.snapshot().manual.Liora and f.host.load().manual=="")
        end
        peer.ui.act("reply",id,"Ready")
        assert(#peer.frames+#peer.commands==0 and not lead.ui.snapshot().check.complete)

        -- The generic listener captures the entire tail including the closing
        -- quote, so that an apostrophe inside a guild macro is preserved.
        local function say(f,body,who)
            local sender=who or "Liora"
            if channel=="Group" then f.events.Lifeline1414custom("",sender,body.."'")
            elseif channel=="Raid" then f.events.Lifeline5112custom("",sender,body)
            else f.events.Lifeline6723custom("",sender,"Cleric_Room:"..f.channelIndex,body.."'") end
        end
        local m=s.macros.Liora
        assert(m.ready==prefix.."Here Liora 2 for Thorne" and m.decline==prefix.."Hold 2 for Thorne")
        assert(m.heal==prefix.."Cast 22222 on %T then Mira" and m.skip==prefix.."Pass 2 on Thorne to Mira")
        assert(m.incoming==prefix.."22222 landing on %T 22222" and m.next==prefix.."2 Mira you're on deck!")
        say(lead,"Here Liora 2 for Thorne","Mira")
        say(lead,"Here Liora 1 for Thorne")
        say(lead,"Here Liora 2 for Other")
        if engine.joined(channel) then lead.events.Lifeline6723custom("","Liora","Other:1","Here Liora 2 for Thorne'") end
        if channel=="Group" then
            lead.events.Lifeline1414custom("","Liora","Here Liora 2 for Thorne") -- missing closing quote
        else assert(not lead.events.Lifeline1414custom) end
        assert(not lead.ui.snapshot().check.complete)
        say(lead,"Here Liora 2 for Thorne")
        assert(lead.ui.snapshot().check.complete)
        say(lead,"Hold 2 for Thorne")
        lead.ui.act("manualReady",id,"Liora")
        lead.ui.act("beginHeal",id,s.token)
        assert(not lead.ui.snapshot().check.complete and #lead.frames==1 and #lead.commands==1)
        say(lead,"Here Liora 2 for Thorne")
        lead.ui.act("beginHeal",id,s.token)
        lead.ui.act("beginHeal",id,s.token)
        assert(#lead.frames==2 and #lead.commands==4 and lead.commands[3]=="/cast 4")
        message(lead,"heal")(third)
        message(lead,"heal")(peer)
        peer.command("heal",peer.ui.snapshot().token)
        assert(#peer.frames+#peer.commands==0)
        say(lead,"Cast 22222 on Thorne then Aldren")
        say(lead,"Cast 22222 on Other then Mira")
        assert(not third.events.Lifeline1414custom and not third.events.Lifeline6723custom and not third.events.Lifeline5112custom)
        assert(not third.ui.snapshot().turn and #lead.frames==2)
        local final="Cast 22222 on Thorne then Mira"
        if channel=="Group" then
            assert(lead.patterns.Lifeline1414custom=="#1# tells the group, '#2#")
            final="2 Mira you're on deck!"
            say(lead,"22222 landing on Thorne 22222")
            lead.step(15100)
            say(lead,final)
            assert(#lead.frames==2)
            say(lead,"22222 landing on Thorne 22222")
            assert(#lead.frames==2)
        elseif engine.joined(channel) then
            final="Pass 2 on Thorne to Mira"
        end
        say(lead,final)
        say(lead,final)
        assert(#lead.frames==3 and #lead.commands==4)
        assert(lead.frames[3]:find(engine.joined(channel) and "Manual 2 Skipping " or "Manual 2 Healing ",1,true))
        third.listener("Aldren",lead.frames[3],"lifeline")
        assert(third.ui.snapshot().turn and #third.commands==0)
        for _,f in ipairs({lead,peer,third}) do
            f.ui.act("reset")
            assert(not f.ui.snapshot().manual.Liora)
            assert(not f.events.Lifeline1414custom and not f.events.Lifeline6723custom and not f.events.Lifeline5112custom)
        end
        local c=lead.ui.snapshot().config
        for _,key in ipairs(engine.formatKeys) do c[key]="" end
        assert(lead.ui.act("save",c))
        assert(not lead.events.Lifeline1414custom and not lead.events.Lifeline6723custom and not lead.events.Lifeline5112custom)
    end)
end

test("manual fallback excludes a reserve, declines, failed sends and expired checks",function()
    local lead,peer=rotation("Group",nil,true,true)
    local first=checkAction(lead,"run")
    first(peer)
    local old=lead.ui.snapshot().check.id
    lead.ui.act("useManual",old,"Mira")
    lead.refused=true
    lead.ui.act("useManual",old,"Liora")
    lead.refused=false
    assert(not lead.ui.snapshot().manual.Liora and not lead.ui.snapshot().check.canManual.Mira)
    assert(#lead.frames+#lead.commands==0)
    checkAction(peer,"reply",old,"Not ready")(lead)
    lead.ui.act("useManual",old,"Liora")
    assert(lead.ui.snapshot().check.replies.Liora=="Not ready" and #lead.commands+#lead.frames==0)
    checkAction(lead,"check",old)(peer)
    local current=lead.ui.snapshot().check.id
    assert(current~=old and lead.ui.snapshot().check.canManual.Liora)
    lead.ui.act("useManual",old,"Liora")
    peer.listener("Aldren","C1 "..peer.ui.snapshot().tag.." Manual slot 2 ["..old.."]","lifeline")
    assert(not peer.ui.snapshot().manual.Liora and #lead.frames+#lead.commands==0)
    lead.step(60000)
    lead.ui.act("useManual",current,"Liora")
    assert(not lead.ui.snapshot().check and #lead.frames+#lead.commands==0)
end)

test("the first Lifeline client coordinates a manual opener's existing two-line guild hotkey",function()
    local _,lead,third=rotation("Raid",nil,true,true)
    local c=lead.ui.snapshot().config
    c.order,c.backup,c.manual="Aldren, Liora, Mira","","Aldren"
    for _,f in ipairs({lead,third}) do assert(f.ui.act("save",c)) end
    lead.ui.act("run")
    local id=assert(lead.ui.snapshot().check).id
    message(lead,"check")(third)
    checkAction(third,"reply",id,"Ready")(lead)
    lead.ui.act("manualReady",id,"Aldren")
    local pending=lead.ui.snapshot()
    assert(pending.check.complete and pending.active=="Aldren" and not pending.turn)
    local frames,lines=#lead.frames,#lead.commands
    lead.ui.act("beginHeal",id,pending.token)
    assert(lead.ui.snapshot().check.complete and #lead.frames==frames and #lead.commands==lines)
    lead.ui.act("begin",id)
    assert(#lead.commands==lines+1 and lead.commands[#lead.commands]=="/rsay Chain started - Aldren first on Thorne.")
    message(lead,"begin")(third)
    assert(lead.ui.snapshot().active=="Aldren" and third.ui.snapshot().active=="Aldren")
    assert(lead.patterns.Lifeline5112incoming=="#1# channel 5112 #2# INC CH on #3#")
    assert(lead.patterns.Lifeline5112successor=="#1# channel 5112 #2# you're next!! #3#")
    local function inc(f)
        f.events.Lifeline5112incoming("","Aldren","11111","Thorne 11111")
    end
    local function nextLine(f)
        f.events.Lifeline5112successor("","Aldren","11111 Liora","11111")
    end
    frames,lines=#lead.frames,#lead.commands
    inc(lead)
    lead.step(15100)
    nextLine(lead)
    assert(not lead.ui.snapshot().turn and #lead.frames==frames)
    inc(third)
    nextLine(third)
    assert(third.ui.snapshot().active=="Aldren" and #third.commands==0 and #third.frames==0)
    inc(lead)
    assert(not lead.ui.snapshot().turn and #lead.frames==frames)
    lead.step(10000)
    nextLine(lead)
    nextLine(lead)
    assert(lead.ui.snapshot().turn and #lead.frames==frames+1 and #lead.commands==lines)
    third.listener("Liora",lead.frames[#lead.frames],"lifeline")
    assert(third.ui.snapshot().active=="Liora" and #third.commands==0)
end)

test("losing UCS never falls back to a visible ready vote or a second cast",function()
    local lead,peer=rotation("Group",nil,false,true)
    lead.ucs="offline"
    lead.ui.act("run")
    assert(not lead.ui.snapshot().check and #lead.commands==0 and #lead.frames==0)
    lead.ucs="ready"
    local request=checkAction(lead,"run")
    request(peer)
    local id=lead.ui.snapshot().check.id
    peer.refused=true
    peer.ui.act("reply",id,"Ready")
    assert(not peer.ui.snapshot().check.response and #peer.commands==0 and #peer.frames==0)
    peer.refused=false
    checkAction(peer,"reply",id,"Ready")(lead)
    local token=lead.ui.snapshot().token
    lead.ucs="offline"
    lead.ui.act("beginHeal",id,token)
    assert(lead.ui.snapshot().check.complete and #lead.commands==0 and #lead.frames==0)
    lead.ucs,lead.refused="ready",true
    lead.ui.act("beginHeal",id,token)
    local state=lead.ui.snapshot()
    assert(state.canResend and not state.turn and #lead.frames==0)
    assert(#lead.commands==2 and lead.commands[2]=="/cast 4")
    lead.refused=false
    lead.ui.act("resend",state.resendId)
    assert(#lead.frames==1 and #lead.commands==3)
    assert(lead.commands[3]=="/gsay Healing Thorne - Liora next in 3.0s")
    message(lead,"heal")(peer)
    assert(peer.ui.snapshot().turn and #peer.commands==0)
end)

test("changing the auto-raid leader blocks an opening heal even before the host refresh",function()
    local lead,peer=rotation("Group",nil,false,true)
    local id=readyCheck(lead,peer)
    -- The group is still reachable and UCS still reports ready for the old audience.
    lead.leader=2
    lead.ui.act("beginHeal",id,lead.ui.snapshot().token)
    assert(#lead.commands==0 and #lead.frames==0)
    lead.step(500)
    assert(not lead.ui.snapshot().check and lead.ui.snapshot().mode=="Stopped")
end)

for _,channel in ipairs({"Raid","Group","@Cleric_Room","Hidden UCS"}) do
    test("Start and Cast plus manual resend recover a dropped opener via "..channel,function()
        local lead,peer=rotation(channel)
        local token=lead.ui.snapshot().token
        local id=readyCheck(lead,peer)
        lead.ui.act("beginHeal",id,"wrong")
        lead.ui.act("beginHeal","stale",token)
        lead.ready=false
        lead.ui.act("beginHeal",id,token)
        assert(#lead.commands==0 and #(lead.frames or {})==0 and lead.ui.snapshot().check.complete)
        lead.ready=true
        lead.ui.act("beginHeal",id,token)
        lead.ui.act("beginHeal",id,token)
        local hidden=channel==engine.hidden
        local out=hidden and lead.frames or lead.commands
        assert(#lead.commands==(hidden and 2 or 3) and #(lead.frames or {})==(hidden and 1 or 0))
        assert(lead.commands[1]=="/target id 42" and lead.commands[2]=="/cast 4")
        local first=out[#out]
        assert(first:match(" Healing Thorne %- Liora next in 3%.0s %[%x+%-%d+%]$"))
        assert(peer.ui.snapshot().needsCheck and peer.ui.snapshot().check.response=="Ready")
        lead.step(1500)
        if engine.joined(channel) then lead.ui.room(channel,lead.channelIndex) end
        local s=lead.ui.snapshot()
        assert(s.active=="Liora" and s.canResend and s.left==1500)
        local count=#out
        lead.ui.act("resend","wrong")
        lead.ui.act("resend",s.resendId)
        assert(#out==count+1 and out[#out]==first and lead.ui.snapshot().left==1500)
        if hidden then assert(#lead.commands==2) end
        local retry=message(lead,"heal")
        retry(peer)
        assert(peer.ui.snapshot().turn and not peer.ui.snapshot().needsCheck and #peer.commands==0)
        peer.step(1250)
        retry(peer)
        assert(peer.ui.snapshot().turn and peer.ui.snapshot().left==1750)
        if engine.joined(channel) then peer.ui.room(channel,peer.channelIndex) end
        peer.command("skip",peer.ui.snapshot().token)
        local skip=message(peer,"skip")
        skip(lead)
        assert(lead.ui.snapshot().turn and not lead.ui.snapshot().canResend)
        lead.ui.act("resend",s.resendId)
        assert(#out==count+1)
    end)

    test("one opener and a one-turn backup with separate spell via "..channel,function()
        local lead,peer,backup=rotation(channel,nil,true)
        local hidden,room=channel==engine.hidden,engine.joined(channel)
        local team={lead,peer,backup}
        backup.loaded,backup.service=true,"v1:ready"
        assert(backup.ui.alerts("save",{enabled=true,style="chime"}))
        for _,f in ipairs(team) do
            f.step(60000)
            if room then f.ui.room(channel,f.channelIndex) end
            assert(#f.commands==0 and (not hidden or #f.frames==0))
        end
        assert(peer.ui.snapshot().mode=="Ready" and backup.ui.snapshot().mode=="Standby")
        lead.command("heal",lead.ui.draft("heal").token)
        lead.command("skip",lead.ui.draft("skip").token)
        lead.ui.act("cover")
        assert(lead.ui.snapshot().needsCheck and lead.ui.snapshot().active=="Aldren")
        assert(#lead.commands==0 and (not hidden or #lead.frames==0))
        launch(lead,peer,backup)
        for _,f in ipairs(team) do
            assert(f.ui.snapshot().active=="Aldren")
            assert(#f.commands==0 and (not hidden or #f.frames==0))
        end
        lead.command("heal",lead.ui.draft("heal").token)
        local opening=message(lead,"heal")
        opening(peer)
        opening(backup)
        local s=peer.ui.snapshot()
        assert(s.turn and s.mode=="Running" and s.left==3000 and #peer.commands==0)
        assert(backup.ui.snapshot().active=="Liora" and backup.ui.snapshot().mode=="Standby")
        backup.command("heal",backup.ui.draft("heal").token)
        assert(#backup.commands==0 and (not hidden or #backup.frames==0))

        local caller,other=lead,peer
        if channel=="Group" or room then caller,other=peer,lead end
        caller.ui.act("cover","Liora","Thorne")
        local coverage=message(caller,"cover")
        coverage(backup,"Outsider")
        assert(not backup.ui.snapshot().pendingCover and #backup.commands==0)
        coverage(other)
        coverage(backup)
        coverage(backup)
        local id=backup.ui.snapshot().pendingCover.id
        for _,f in ipairs(team) do
            s=f.ui.snapshot()
            assert(s.pendingCover.id==id and s.pendingCover.by==caller.player.name and s.pendingCover.left==10)
            assert(not s.covering and s.active=="Liora" and s.turn==(f==peer))
        end
        backup.command("heal",backup.ui.draft("heal").token)
        backup.ui.act("acceptCover","expired")
        assert(#backup.commands==0 and (not hidden or #backup.frames==0))
        backup.ui.act("acceptCover",id)
        local acceptance
        if hidden then
            assert(#backup.frames==1)
            acceptance=message(backup,"cover")
        else
            assert(#backup.commands==2)
            local index=backup.commands[1]:find(" Cover ",1,true) and 1 or 2
            acceptance=message(backup,"cover",table.remove(backup.commands,index))
        end
        acceptance(lead,"Outsider")
        assert(not lead.ui.snapshot().covering)
        acceptance(lead)
        acceptance(peer)
        for _,f in ipairs(team) do
            s=f.ui.snapshot()
            assert(not s.pendingCover and s.covering and s.active=="Mira" and s.scheduled=="Liora" and s.next=="Aldren")
        end
        assert(backup.ui.snapshot().turn and #backup.commands==1)
        assert(backup.commands[1]=="/sentinel notify lifeline cover chime Thorne")
        backup.command("heal",backup.ui.draft("heal").token)
        assert(backup.commands[2]=="/target id 42" and backup.commands[3]=="/cast 2")
        local handoff=message(backup,"heal")
        handoff(lead)
        handoff(peer)
        coverage(backup) -- stale request for the previous slot
        acceptance(peer)
        for _,f in ipairs(team) do
            s=f.ui.snapshot()
            assert(not s.pendingCover and not s.covering and s.active=="Aldren")
            assert(s.mode==(f==backup and "Standby" or "Running"))
        end
        backup.step(60000)
        assert(backup.ui.snapshot().mode=="Standby" and #backup.commands==(hidden and 3 or 4))
        if hidden then assert(#backup.frames==2) end
    end)
end

test("missed start recovers on a matching call relay without a timer or a cast",function()
    local lead,peer=rotation("Group","Call relay")
    local id=readyCheck(lead,peer)
    lead.ui.act("beginHeal",id,lead.ui.snapshot().token)
    assert(#lead.commands==0 and lead.ui.snapshot().check.complete)
    local start=checkAction(lead,"begin",id)
    lead.command("heal",lead.ui.snapshot().token)
    assert(#lead.commands==1 and lead.commands[1]:match("^/gsay Handoff for Thorne %- Liora next %[%x+%-%d+%]$"))
    local relay=message(lead,"relay")
    relay(peer,"Outsider")
    assert(peer.ui.snapshot().needsCheck)
    relay(peer)
    start(peer) -- late announcement cannot put the peer back on the opening slot
    peer.step(60000)
    assert(peer.ui.snapshot().turn and peer.ui.snapshot().mode=="Listening" and #peer.commands==0)
end)

test("the next valid call repairs a dropped turn without accepting a delayed replay",function()
    local lead,second,third=clientFixture("Aldren"),clientFixture("Liora"),clientFixture("Mira")
    local c=engine.defaults("Aldren")
    c.target,c.order="Thorne","Aldren, Liora, Mira"
    for _,f in ipairs({lead,second,third}) do
        f.start()
        assert(f.ui.act("save",c))
    end
    launch(lead,second,third)
    lead.command("heal",lead.ui.snapshot().token)
    local opening=message(lead,"heal")
    opening(second) -- third misses this one
    second.command("heal",second.ui.snapshot().token)
    local handoff=message(second,"heal")
    handoff(third,"Aldren")
    assert(not third.ui.snapshot().turn)
    handoff(third)
    assert(third.ui.snapshot().turn and #third.commands==0)
    third.command("skip",third.ui.snapshot().token)
    local skipped=message(third,"skip")
    skipped(lead) -- lead missed the second healer's call
    handoff(lead)
    opening(third)
    assert(lead.ui.snapshot().turn and third.ui.snapshot().active=="Aldren")
    assert(#lead.commands==3 and #second.commands==3 and #third.commands==1)
end)

test("resending a separate start cannot reset timing or replay it after a handoff",function()
    local lead,peer=rotation("Raid")
    local id=readyCheck(lead,peer)
    lead.ui.act("begin",id)
    local first=lead.commands[1]
    assert(first:match("^/rsay Chain started "))
    lead.step(1200)
    local s=lead.ui.snapshot()
    assert(s.canResend and s.left==1800)
    lead.ui.act("resend",s.resendId)
    assert(#lead.commands==2 and lead.commands[2]==first and lead.ui.snapshot().left==1800)
    local start=message(lead,"begin")
    start(peer)
    assert(not peer.ui.snapshot().needsCheck and peer.ui.snapshot().mode=="Ready")
    lead.command("skip",s.token)
    local skipped=message(lead,"skip")
    lead.ui.act("resend",s.resendId)
    assert(#lead.commands==3 and lead.ui.snapshot().resendId~=s.resendId)
    skipped(peer)
    start(peer)
    assert(peer.ui.snapshot().turn and #peer.commands==0)
end)

test("a refused first UCS handoff can be resent after the cast without a second cast",function()
    local lead,peer=rotation("Hidden UCS")
    local id=readyCheck(lead,peer)
    lead.refused=true
    lead.ui.act("beginHeal",id,lead.ui.snapshot().token)
    assert(#lead.commands==2 and lead.commands[2]=="/cast 4" and #lead.frames==0)
    lead.step(1400)
    local s=lead.ui.snapshot()
    assert(s.canResend and not s.turn and #lead.frames==0)
    lead.ui.act("beginHeal",id,s.token)
    lead.refused=false
    lead.ui.act("resend",s.resendId)
    assert(#lead.commands==2 and #lead.frames==1)
    local call=message(lead,"heal")
    call(peer)
    assert(peer.ui.snapshot().turn and #peer.commands==0 and #peer.frames==0)
end)

test("declining, cancelling or timing out a request leaves the scheduled healer in place",function()
    local lead,peer,backup=rotation("Group",nil,true)
    launch(lead,peer,backup)
    local function request()
        lead.ui.act("cover","Aldren","Thorne")
        local call=message(lead,"cover")
        call(peer)
        call(backup)
        assert(lead.ui.snapshot().pendingCover.canCancel and backup.ui.snapshot().pendingCover.mine)
        return lead.ui.snapshot().pendingCover.id
    end
    local function unchanged()
        for _,f in ipairs({lead,peer,backup}) do
            local s=f.ui.snapshot()
            assert(not s.pendingCover and not s.covering and s.active=="Aldren")
        end
    end
    local first=request()
    backup.ui.act("declineCover",first)
    local declined=message(backup,"cover")
    declined(lead)
    declined(peer)
    unchanged()
    local second=request()
    declined(lead)
    assert(lead.ui.snapshot().pendingCover.id==second and first~=second)
    lead.ui.act("cancelCover",second)
    local cancelled=message(lead,"cover")
    cancelled(peer)
    cancelled(backup)
    unchanged()
    local last=request()
    for _,f in ipairs({lead,peer,backup}) do
        f.step(9999)
        assert(f.ui.snapshot().pendingCover.left==1)
        f.step(1)
    end
    backup.ui.act("acceptCover",last)
    unchanged()
    assert(#backup.commands==1 and #lead.commands==4 and #peer.commands==0)
end)

test("a healer may share their own mana status, never someone else's",function()
    local lead,peer=rotation("Group")
    launch(lead,peer)
    peer.ui.act("status","Liora","OOM")
    local unavailable=message(peer,"status")
    unavailable(lead,"Other")
    assert(not lead.ui.snapshot().status.Liora)
    unavailable(lead)
    assert(lead.ui.snapshot().status.Liora=="OOM")
    peer.ui.act("status","Liora","Ready")
    local restored=message(peer,"status")
    restored(lead)
    assert(lead.ui.snapshot().status.Liora=="Ready")
    peer.ui.act("status","Aldren","OOM")
    assert(#peer.commands==2 and #lead.commands==0)
end)

for channel,prefix in pairs({Raid="/rsay ",Group="/gsay ",["@Cleric_Room"]="/3 "}) do
    test("only the assigned backup can accept and cast with one press on "..channel,function()
        local lead,peer,backup=rotation(channel,nil,true,true)
        launch(lead,peer,backup)
        lead.ui.act("cover","Aldren","Thorne")
        local request=message(lead,"cover")
        request(peer)
        request(backup)
        local s=backup.ui.snapshot()
        local id=s.pendingCover.id
        lead.ui.act("coverHeal",id,lead.ui.snapshot().token)
        peer.ui.act("coverHeal",id,peer.ui.snapshot().token)
        assert(#lead.frames==1 and #lead.commands==1 and #peer.frames+#peer.commands==0)
        assert(s.pendingCover.mine and s.config.spell=="Nature's Touch" and not s.turn)
        backup.ready=false
        backup.ui.act("coverHeal",id,s.token)
        assert(#backup.frames+#backup.commands==0 and backup.ui.snapshot().pendingCover.id==id)
        backup.ready=true
        backup.targetName="Wrong"
        backup.ui.act("coverHeal",id,s.token)
        assert(#backup.frames==0 and #backup.commands==1 and backup.commands[1]=="/target id 42")
        assert(backup.ui.snapshot().pendingCover.id==id)
        backup.targetName="Thorne"
        backup.ui.act("coverHeal",id,s.token)
        backup.ui.act("coverHeal",id,s.token)
        assert(#backup.frames==2 and #backup.commands==4)
        assert(backup.commands[2]==prefix.."Cover accepted by Mira")
        assert(backup.commands[3]=="/cast 2")
        assert(backup.commands[4]==prefix.."Healing Thorne - Liora next in 3.0s")
        local acceptance=message(backup,"cover",backup.frames[1])
        local handoff=message(backup,"heal",backup.frames[2])
        for _,f in ipairs({lead,peer}) do
            acceptance(f)
            assert(f.ui.snapshot().active=="Mira" and f.ui.snapshot().covering)
            handoff(f)
            handoff(f)
            assert(f.ui.snapshot().active=="Liora" and not f.ui.snapshot().covering)
        end
        assert(peer.ui.snapshot().turn and backup.ui.snapshot().mode=="Standby")
    end)
end

test("a call relay can accept cover but cannot cast on acceptance",function()
    local lead,peer,backup=rotation("Group","Call relay",true,true)
    launch(lead,peer,backup)
    lead.ui.act("cover","Aldren","Thorne")
    message(lead,"cover")(backup)
    local s=backup.ui.snapshot()
    backup.ui.act("coverHeal",s.pendingCover.id,s.token)
    assert(#backup.frames+#backup.commands==0 and backup.ui.snapshot().pendingCover.id==s.pendingCover.id)
    backup.ui.act("acceptCover",s.pendingCover.id)
    assert(backup.ui.snapshot().turn and #backup.frames==1 and #backup.commands==1)
    assert(backup.commands[1]=="/gsay Cover accepted by Mira")
end)

test("a refused UCS cover answer leaves the scheduled healer able to call",function()
    local lead,peer,backup=rotation("Hidden UCS",nil,true)
    launch(lead,peer,backup)
    lead.ui.act("cover","Aldren","Thorne")
    local request=message(lead,"cover")
    request(peer)
    request(backup)
    local id=backup.ui.snapshot().pendingCover.id
    backup.refused=true
    backup.ui.act("acceptCover",id)
    assert(not backup.ui.snapshot().turn and #backup.frames==0 and #backup.commands==0)
    lead.command("heal",lead.ui.snapshot().token)
    local opening=message(lead,"heal")
    opening(peer)
    opening(backup)
    backup.refused=false
    backup.ui.act("acceptCover",id)
    assert(#backup.frames==0 and #backup.commands==0 and peer.ui.snapshot().turn)
    for _,f in ipairs({lead,peer,backup}) do
        local s=f.ui.snapshot()
        assert(s.active=="Liora" and not s.pendingCover and not s.covering)
    end
end)

test("retracting a ready vote on reset blocks both launch actions",function()
    local lead,peer=rotation("Group")
    local id=readyCheck(lead,peer)
    peer.ui.act("reset")
    assert(#peer.commands==1 and peer.commands[1]:find("Not ready",1,true))
    local retract=message(peer,"reply")
    retract(lead)
    assert(not lead.ui.snapshot().check.complete and lead.ui.snapshot().check.replies.Liora=="Not ready")
    lead.ui.act("begin",id)
    lead.ui.act("beginHeal",id,lead.ui.snapshot().token)
    assert(#lead.commands==0 and not peer.ui.snapshot().check)
end)

for _,channel in ipairs({"Hidden UCS","Group"}) do
    test("switching rooms, raid leaders or zones never forwards old votes via "..channel,function()
        for _,change in ipairs({"room","leader","zone"}) do
            local lead,peer=rotation(channel,nil,false,channel~="Hidden UCS")
            local id=readyCheck(lead,peer)
            local previous=peer.selected
            if change=="room" then
                assert(peer.ui.sync("ucsAudience","Named",{name="DifferentTeam",enabled=true}))
            elseif change=="leader" then
                peer.leader=2
            else
                peer.player.zone_id=8
            end
            peer.step(500)
            if change~="zone" then assert(peer.selected~=previous) end
            assert(peer.ui.snapshot().mode=="Stopped" and not peer.ui.snapshot().check)
            peer.ui.act("reply",id,"Not ready")
            assert(#peer.frames==0 and #peer.commands==0,change)
        end
    end)
end

test("a backup can accept a different gem and cover the opener over a live quiet mirror",function()
    local lead,peer,backup=clientFixture("Aldren"),clientFixture("Liora"),clientFixture("Mira")
    backup.spell,backup.gem="Nature's Touch",2
    for _,f in ipairs({lead,peer,backup}) do f.addCustom() f.start() end
    local c=engine.defaults("Aldren")
    c.target,c.order,c.backup="Thorne","Aldren, Liora","Mira"
    assert(lead.ui.act("save",c))
    assert(lead.ui.sync("send","Hidden UCS",lead.ui.sync("view").id))
    lead.step(500)
    for _,f in ipairs({peer,backup}) do
        f.listener("Aldren",lead.frames[1],"lifeline")
        local item=assert(f.ui.sync("view").offer)
        if f==backup then assert(f.ui.sync("spell",item.ticket,backup.spell)) end
        assert(f.ui.sync("accept",item.ticket,{follow=true,live=true}))
        lead.listener(f.player.name,f.frames[1],"lifeline")
    end
    assert(backup.ui.snapshot().config.spell==backup.spell)
    launch(lead,peer,backup)
    lead.ui.act("cover","Aldren","Thorne")
    local tail=assert(lead.commands[1]:match("^/rsay Cover (.+)$"))
    assert(lead.frames[2]:match("^L1 %x+ C1 %x+ Cover "))
    -- The backup sees only the quiet request. The second cleric sees both copies.
    backup.listener("Aldren",lead.frames[2],"lifeline")
    peer.events.Lifeline5112cover("","Aldren",tail)
    peer.listener("Aldren",lead.frames[2],"lifeline")
    local id=backup.ui.snapshot().pendingCover.id
    assert(peer.ui.snapshot().pendingCover.id==id and not backup.ui.snapshot().turn)
    assert(#backup.commands==0 and #peer.commands==0)
    backup.ui.act("acceptCover",id)
    assert(backup.frames[2]:match("^L1 %x+ C1 %x+ Cover "))
    local acceptance=message(backup,"cover")
    lead.listener("Mira",backup.frames[2],"lifeline")
    acceptance(peer)
    peer.listener("Mira",backup.frames[2],"lifeline")
    assert(backup.ui.snapshot().turn and peer.ui.snapshot().active=="Mira" and lead.ui.snapshot().covering)
    backup.command("heal",backup.ui.draft("heal").token)
    assert(backup.commands[3]=="/cast 2" and backup.commands[4]:match("^/rsay Healing Thorne %- Liora next in 3%.0s %[%x+%-%d+%]$"))
    local handoff=message(backup,"heal")
    for _,f in ipairs({lead,peer}) do
        f.listener("Mira",backup.frames[3],"lifeline")
        handoff(f)
        assert(f.ui.snapshot().active=="Liora" and f.ui.snapshot().mode=="Running")
    end
    assert(backup.ui.snapshot().mode=="Standby" and not backup.ui.snapshot().covering)
    assert(#lead.commands==1 and #peer.commands==0 and #backup.commands==4)
end)

test("stopping and zoning require a fresh ready check after local reset or ready press",function()
    local lead,f=clientFixture("Aldren"),clientFixture()
    lead.start()
    f.start()
    local c=engine.defaults("Liora")
    c.target,c.order="Thorne","Aldren, Liora"
    assert(lead.ui.act("save",c))
    assert(f.ui.act("save",c) and f.ui.snapshot().mode=="Ready")
    local function handoff()
        lead.command("heal",lead.ui.draft("heal").token)
        return message(lead,"heal")
    end
    launch(lead,f)
    for _,action in ipairs({"run","reset"}) do
        local old=handoff()
        lead.ui.act("reset")
        if action=="run" then f.command("stop")
        else f.player.zone_id=8 f.step(500) end
        old(f)
        assert(f.ui.snapshot().mode=="Stopped" and not f.ui.snapshot().turn)
        f.ui.act(action)
        assert(f.ui.snapshot().mode=="Ready" and f.ui.snapshot().needsCheck)
        old(f)
        assert(not f.ui.snapshot().turn)
        launch(lead,f)
        old(f)
        assert(not f.ui.snapshot().turn)
        handoff()(f)
        assert(f.ui.snapshot().turn and f.ui.snapshot().mode=="Running" and #f.commands==0)
    end
end)

test("reloading the opener in the same second starts a distinct check without reviving old replies",function()
    local lead,peer=clientFixture("Aldren"),clientFixture("Liora")
    local c=engine.defaults("Aldren")
    c.target,c.order="Thorne","Aldren, Liora"
    for _,f in ipairs({lead,peer}) do
        f.start()
        assert(f.ui.act("save",c))
    end
    local original=checkAction(lead,"run")
    local old=lead.ui.snapshot().check.id
    original(peer)
    local stale=checkAction(peer,"reply",old,"Ready")
    peer.ui.act("reset")
    lead.start() -- reload the active plan with both clocks unchanged
    local replacement=checkAction(lead,"run")
    local id=lead.ui.snapshot().check.id
    assert(id~=old)
    replacement(peer)
    original(peer)
    stale(lead)
    assert(peer.ui.snapshot().check.id==id and not peer.ui.snapshot().check.response)
    assert(lead.ui.snapshot().check.count==1 and not lead.ui.snapshot().check.complete)
    local ready=checkAction(peer,"reply",id,"Ready")
    ready(lead)
    assert(lead.ui.snapshot().check.complete)
end)

local function hiddenTeam()
    local lead,peer=clientFixture("Aldren"),clientFixture()
    for _,f in ipairs({lead,peer}) do
        f.addCustom()
        f.start()
        assert(f.ui.sync("ucsAudience","Named",{name="HSAddons",enabled=true}))
        assert(f.listener and f.ui.snapshot().ucs=="ready")
    end
    local c=engine.defaults("Aldren")
    c.target,c.order,c.channel,c.follow="Thorne","Aldren, Liora","Hidden UCS",true
    c.groups,c.other="Private groups","Private assignments"
    assert(lead.ui.act("save",c))
    return lead,peer,c
end

test("a missing, declined, expired or unrelated UCS reply cannot launch the rotation",function()
    local lead,peer,c=hiddenTeam()
    assert(peer.ui.act("save",c))
    local check=checkAction(lead,"run")
    local id=lead.ui.snapshot().check.id
    check(peer,"Outsider")
    assert(not peer.ui.snapshot().check)
    check(peer)
    assert(peer.ui.snapshot().check.id==id and #peer.frames==0)
    lead.ui.act("begin",id)
    assert(lead.ui.snapshot().needsCheck and #lead.frames==0)
    local decline=checkAction(peer,"reply",id,"Not ready")
    decline(lead)
    assert(lead.ui.snapshot().check.replies.Liora=="Not ready")
    lead.ui.act("begin",id)
    assert(lead.ui.snapshot().needsCheck and #lead.frames==0)
    for _,f in ipairs({lead,peer}) do
        f.step(60000)
        assert(not f.ui.snapshot().check and f.ui.snapshot().needsCheck and #f.commands==0)
    end

    local again=checkAction(lead,"run")
    local fresh=lead.ui.snapshot().check.id
    assert(fresh~=id)
    again(peer)
    peer.ui.act("reply",id,"Ready")
    peer.refused=true
    peer.ui.act("reply",fresh,"Ready")
    assert(not peer.ui.snapshot().check.response and #peer.frames+#peer.commands==0)
    peer.refused=false
    local ready=checkAction(peer,"reply",fresh,"Ready")
    ready(lead,"Outsider")
    assert(not lead.ui.snapshot().check.complete)
    ready(lead)
    decline(lead) -- a reply from the expired check cannot retract the current vote
    assert(lead.ui.snapshot().check.complete)
    local retract=checkAction(peer,"reply",fresh,"Not ready")
    retract(lead)
    ready(lead) -- an older reply arriving late cannot undo a change of mind
    assert(not lead.ui.snapshot().check.complete)
    local confirm=checkAction(peer,"reply",fresh,"Ready")
    confirm(lead)
    assert(lead.ui.snapshot().check.complete)
    lead.ui.act("begin",id)
    lead.refused=true
    lead.ui.act("begin",fresh)
    assert(lead.ui.snapshot().needsCheck and lead.ui.snapshot().check.complete and #lead.frames+#lead.commands==0)
    lead.refused=false
    local start=checkAction(lead,"begin",fresh)
    start(peer,"Outsider")
    assert(peer.ui.snapshot().needsCheck)
    start(peer)
    assert(not peer.ui.snapshot().needsCheck and #peer.commands+#lead.commands==0)
end)

test("UCS settings follow the character and profile, and single-channel hosts cannot silently join",function()
    local f=clientFixture()
    f.start()
    assert(f.ui.snapshot().ucs=="unsupported" and not f.ui.sync("ucs",true))
    f.addUcs("idle")
    f.start()
    assert(f.ui.snapshot().ucs=="update" and not f.ui.sync("ucs",true) and not f.listener)
    f.addCustom()
    f.start()
    assert(f.ui.sync("ucsAudience","Named",{name="NightTeam",enabled=false}) and not f.listener)
    f.noEvents=true
    assert(not f.ui.sync("ucs",true) and not f.listener)
    f.noEvents,f.writeError=false,true
    assert(not f.ui.sync("ucs",true) and not f.listener)
    f.writeError=false
    assert(f.ui.sync("ucs",true) and f.listener and f.file:find("/ucs-",1,true))
    f.ucs="joining"
    f.start()
    assert(f.listener and f.ui.snapshot().ucsEnabled and f.ui.snapshot().ucs=="joining")
    f.ucs="ready"
    f.world="Elsewhere"
    f.start()
    assert(f.selected~="NightTeam" and f.ui.snapshot().ucsMode=="Auto raid")
    f.world,f.login="Test","another.example"
    f.start()
    assert(f.selected~="NightTeam" and f.ui.snapshot().ucsMode=="Auto raid")
    f.login=nil
    f.world,f.player.name="Test","Mira"
    f.start()
    assert(f.selected~="NightTeam" and f.ui.snapshot().ucsMode=="Auto raid")
    f.player.name="Liora"
    f.start()
    assert(f.listener and f.ui.snapshot().ucs=="ready" and f.selected=="NightTeam")
    assert(f.ui.sync("ucs",false) and not f.listener)
    f.start()
    assert(not f.listener and not f.ui.snapshot().ucsEnabled and #f.commands==0 and #f.frames==0)
    f.ucs="disabled"
    assert(not f.ui.sync("ucs",true) and not f.listener)
end)

local function chooseUcs(f,mode,name,enabled)
    return f.ui.sync("ucsAudience",mode,{name=name,enabled=enabled~=false})
end
test("Auto raid waits for a leader and quietly follows membership without a default fallback",function()
    local f=clientFixture()
    f.addCustom()
    f.player.in_raid=false
    f.start()
    local s=f.ui.snapshot()
    assert(s.ucsMode=="Auto raid" and s.ucsEnabled and s.ucs=="no raid" and not f.listener and not f.selected)
    f.player.in_raid,f.leader=true,0
    f.step(500)
    assert(not f.listener and not f.selected)
    f.leader=1
    f.step(500)
    local first="LLRaid"..engine.tag("aldren")
    assert(f.listener and f.selected==first and not f.joinedOnly and f.ui.snapshot().ucsAudience==first)
    local c=engine.defaults("Liora")
    c.target,c.order,c.channel,c.follow="Thorne","Liora, Aldren","Hidden UCS",false
    assert(f.ui.act("save",c))
    f.ui.act("run")
    local token=f.ui.snapshot().token
    assert(f.ui.sync("send","Hidden UCS",f.ui.sync("view").id))
    f.leader=3
    f.command("heal",token) -- between the roster packet and next refresh
    f.step(500)
    assert(f.selected=="LLRaid"..engine.tag("mira") and f.listener and #f.frames==0)
    assert(f.ui.snapshot().token~=token and f.ui.snapshot().mode=="Stopped")
    assert(f.ui.sync("view").queued==0 and not f.ui.sync("view").version)
    f.command("heal",token)
    assert(#f.commands==0 and #f.frames==0)
    f.player.in_raid=false
    f.step(500)
    assert(f.ui.snapshot().ucs=="no raid" and not f.listener and f.selected~="")
    f.player.in_raid=true
    f.step(500)
    assert(f.listener and f.ui.sync("ucs",false))
    f.start()
    assert(not f.listener and not f.ui.snapshot().ucsEnabled and f.ui.snapshot().ucsMode=="Auto raid")
    f.leader=2
    f.step(500)
    assert(not f.listener and #f.frames==0 and #f.commands==0)
end)

test("auto raid offers, reviews and acknowledgments cannot cross audiences",function()
    local lead,peer=clientFixture("Aldren"),clientFixture()
    for _,f in ipairs({lead,peer}) do f.addCustom() f.start() end
    assert(lead.selected==peer.selected and lead.selected~="")
    local c=engine.defaults("Aldren")
    c.target,c.order,c.channel,c.follow="Thorne","Aldren, Liora","Hidden UCS",true
    assert(lead.ui.act("save",c))
    local id=lead.ui.sync("view").id
    assert(lead.ui.sync("send","Hidden UCS",id))
    lead.step(100)
    local old=peer.listener
    peer.names={"Aldren","Mira"}
    peer.listener("Liora",lead.frames[1],"lifeline")
    assert(not peer.ui.sync("view").offer)
    peer.names=nil
    peer.listener("Aldren",lead.frames[1],"lifeline")
    local offer=assert(peer.ui.sync("view").offer)
    assert(offer.drafts[1].chat:find(peer.selected,1,true))
    assert(peer.ui.sync("accept",offer.ticket,true))
    assert(peer.ui.draft("heal").token==offer.drafts[1].token)
    lead.listener("Liora",peer.frames[1],"lifeline")
    assert(lead.ui.sync("view").rows[2].status=="Accepted")
    assert(chooseUcs(peer,"Named","Healers2"))
    assert(not peer.ui.sync("ready",offer.ticket) and not peer.ui.sync("view").accepted)
    old("Aldren",lead.frames[1],"lifeline")
    assert(not peer.ui.sync("view").offer and #peer.frames==1)
    assert(chooseUcs(lead,"Named","Healers2"))
    assert(not lead.ui.sync("view").version)
    assert(lead.ui.sync("send","Hidden UCS",id))
    lead.step(1400)
    assert(not lead.frames[2]:find("Healers2",1,true))
    lead.listener("Liora",peer.frames[1],"lifeline")
    assert(lead.ui.sync("view").rows[2].status=="Pending")
    peer.listener("Aldren",lead.frames[2],"lifeline")
    local second=assert(peer.ui.sync("view").offer)
    assert(not peer.ui.sync("accept",offer.ticket,true))
    assert(chooseUcs(peer,"Auto raid",""))
    assert(not peer.ui.sync("view").offer and not peer.ui.sync("decline",second.ticket))
    assert(peer.selected:match("^LLRaid") and peer.ui.snapshot().ucsMode=="Auto raid" and #peer.commands==0)
end)

test("generated and joined-only choices are explicit, scoped and never become visible chat",function()
    local f=clientFixture()
    f.addCustom()
    f.start()
    local before=f.selected
    local name=f.ui.sync("generate")
    assert(name:match("^LL%x+$") and name~=f.ui.sync("generate") and f.selected==before)
    for _,invalid in ipairs({"","2team","/say","A B","Alpha:pass","A_B",string.rep("x",25)}) do
        assert(not chooseUcs(f,"Named",invalid) and f.selected==before)
    end
    assert(chooseUcs(f,"Named",name,false) and not f.listener and f.selected==name)
    f.start()
    assert(f.selected==name and not f.listener and not f.joinedOnly)
    assert(f.ui.sync("ucs",true) and f.listener)
    assert(chooseUcs(f,"Joined only","OurTeam") and f.selected=="OurTeam" and f.joinedOnly)
    f.ucs="not joined"
    assert(f.ui.snapshot().ucs=="not joined")
    local c=engine.defaults("Liora")
    c.target,c.order,c.channel,c.follow="Thorne","Liora, Aldren","Hidden UCS",false
    assert(f.ui.act("save",c))
    local id=f.ui.sync("view").id
    for _,status in ipairs({"not joined","disabled"}) do
        f.ucs=status
        f.command("heal",f.ui.snapshot().token)
        assert(not f.ui.sync("send","Hidden UCS",id) and #f.commands==0 and #f.frames==0)
    end
    f.ucs="ready"
    f.start()
    assert(f.selected=="OurTeam" and f.joinedOnly and f.listener)
    for _,room in ipairs({"ourTEAM","OurTeam"}) do
        assert(not f.ui.sync("send","/2 "..room,id))
        c.channel="@"..room
        assert(f.ui.act("save",c))
        f.ui.room(c.channel,2)
        f.command("heal",f.ui.snapshot().token)
    end
    assert(#f.commands==0 and #f.frames==0)
    f.addUcs("ready") -- downgrade to a single-room host
    f.start()
    assert(not f.listener and f.ui.snapshot().ucs=="update" and not f.ui.sync("ucs",true))
    assert(f.ui.snapshot().ucsAudience=="OurTeam" and not f.ui.sync("send","Hidden UCS",f.ui.sync("view").id))
end)

test("older opt-ins migrate to explicit names and old opt-outs never subscribe",function()
    local f=clientFixture()
    f.addCustom()
    f.start()
    assert(not chooseUcs(f,"Default",""))
    assert(chooseUcs(f,"Named","HSAddons"))
    f.data.mode,f.data.name,f.data.generation=nil,nil,nil
    f.start()
    assert(f.listener and f.selected=="HSAddons" and f.ui.snapshot().ucsMode=="Named")
    f.data.enabled=false
    f.start()
    assert(not f.listener and not f.ui.snapshot().ucsEnabled)
    f.data.mode,f.data.name,f.data.generation="Default","HSAddons",2
    f.start()
    assert(not f.listener and f.selected=="HSAddons" and f.ui.snapshot().ucsMode=="Named")
    assert(f.ui.sync("ucs",true) and f.data.mode=="Named" and f.data.name=="HSAddons")
    f.data.mode,f.data.name="Default","OriginalTeam"
    f.start()
    assert(f.listener and f.selected=="OriginalTeam" and f.ui.snapshot().ucsMode=="Named")
    assert(chooseUcs(f,"Named","OurRaid"))
    f.data.name="Invalid:credentials"
    f.start()
    assert(not f.listener and f.ui.snapshot().ucs=="invalid" and not f.selected)
    assert(not f.ui.snapshot().ucsAudience:find("credentials",1,true))
end)

test("hidden hotkeys, addressed replies, handoffs and skips require separate local presses",function()
    local lead,peer=hiddenTeam()
    assert(lead.ui.snapshot().ucsAudience=="HSAddons")
    assert(not lead.ui.sync("send","/3 HSAddons",lead.ui.sync("view").id))
    local function response() return lead.ui.sync("view").rows[2].status end
    assert(lead.ui.sync("send","Hidden UCS",lead.ui.sync("view").id) and #lead.frames==0)
    lead.step(100)
    local first=assert(lead.frames[1])
    assert(first:match("^SY1 P %d+ %x+ 1/1 ") and response()=="Pending")
    peer.listener("Untrusted",first,"lifeline")
    peer.listener("Aldren",first,"another")
    peer.listener("Aldren",first:gsub("SY1","SY2"),"lifeline")
    peer.listener("Aldren",first.."/cast 4","lifeline")
    peer.listener("Aldren",first..string.rep("z",181),"lifeline")
    assert(not peer.ui.sync("view").offer and not peer.ui.snapshot().configured)
    peer.listener("Aldren",first,"lifeline")
    local offer=assert(peer.ui.sync("view").offer)
    assert(offer.route=="Hidden UCS" and offer.config.channel=="Hidden UCS")
    assert(not peer.ui.snapshot().configured and #peer.commands==0 and #peer.frames==0)
    assert(peer.ui.sync("accept",offer.ticket,true))
    local ack=assert(peer.frames[1])
    assert(ack:match("^SY1 A Aldren %d+ %x+ Accepted$"))
    lead.listener("Liora",ack:gsub("Aldren","Other"),"lifeline")
    lead.listener("Other",ack,"lifeline")
    lead.events.Lifeline1416("","Liora",ack:gsub("^SY1 ","SY1] "))
    assert(response()=="Pending")
    lead.listener("Liora",ack,"lifeline")
    assert(response()=="Accepted")
    peer.refused=true
    assert(not peer.ui.sync("ready",offer.ticket) and #peer.commands==0 and #peer.frames==1)
    peer.refused=false
    assert(peer.ui.sync("ready",offer.ticket))
    lead.listener("Liora",peer.frames[2],"lifeline")
    assert(response()=="Ready" and #lead.commands==0 and #peer.commands==0)
    assert(peer.ui.snapshot().mode=="Ready" and lead.ui.snapshot().needsCheck)
    launch(lead,peer)
    local d=lead.ui.draft("heal")
    assert(d.chat:find("Hidden UCS",1,true) and not d.chat:find("/tell",1,true))
    lead.command("heal",d.token)
    assert(#lead.commands==2 and lead.commands[2]=="/cast 4" and #lead.frames==2)
    local handoff=lead.frames[2]
    assert(handoff:match("^C1 %x+ Healing Thorne %- Liora next in 3%.0s %[%x+%-%d+%]$"))
    peer.listener("Other",handoff,"lifeline")
    peer.listener("Aldren",handoff:gsub("^C1 %x+","C1 12345678"),"lifeline")
    peer.listener("Aldren",handoff:gsub("Thorne","Another"),"lifeline")
    peer.events.Lifeline5112heal("","Aldren","Thorne - Liora next in 3.0s")
    assert(not peer.ui.snapshot().turn)
    peer.listener("Aldren",handoff,"lifeline")
    peer.listener("Aldren",handoff,"lifeline")
    assert(peer.ui.snapshot().turn and #peer.commands==0 and #peer.frames==2)
    peer.command("sos",peer.ui.snapshot().token)
    assert(peer.frames[3]:match("^C1 %x+ Extra heals needed on Thorne$"))
    peer.command("skip",peer.ui.snapshot().token)
    assert(peer.frames[4]:match("^C1 %x+ Skipping "))
    lead.listener("Liora",peer.frames[4],"lifeline")
    assert(lead.ui.snapshot().turn and #peer.commands==0 and #lead.commands==2)
    -- Switching transports requires fresh review and fresh replies.
    assert(lead.ui.sync("send","Tells",lead.ui.sync("view").id))
    lead.listener("Liora",peer.frames[2],"lifeline")
    assert(response()=="Pending" and lead.ui.sync("view").version>offer.version)
end)

test("hidden replies stay on UCS with visible calls, decline and cancel never leak via chat",function()
    local lead,peer,c=hiddenTeam()
    c.channel="Raid"
    assert(lead.ui.act("save",c) and lead.ui.sync("send","Hidden UCS",lead.ui.sync("view").id))
    lead.step(100)
    peer.world="Other"
    peer.listener("Aldren",lead.frames[1],"lifeline")
    assert(not peer.ui.sync("view").offer)
    peer.world="Test"
    peer.listener("Aldren",lead.frames[1],"lifeline")
    local offer=assert(peer.ui.sync("view").offer)
    assert(offer.config.channel=="Raid" and offer.drafts[1].chat:match("^/rsay "))
    peer.ucs="offline"
    assert(not peer.ui.sync("accept",offer.ticket) and not peer.ui.snapshot().configured)
    assert(not peer.ui.sync("decline",offer.ticket) and #peer.commands==0 and #peer.frames==0)
    peer.ucs="ready"
    assert(peer.ui.sync("decline",offer.ticket) and #peer.frames==1 and #peer.commands==0)
    lead.listener("Liora",peer.frames[1],"lifeline")
    assert(lead.ui.sync("view").rows[2].status=="Declined")
    peer.listener("Aldren",lead.frames[1],"lifeline")
    assert(peer.ui.sync("view").offer and peer.ui.sync("ucs",false))
    assert(not peer.ui.sync("view").offer and not peer.ui.sync("accept",offer.ticket))
end)

test("hidden multipart presets require trusted senders, never activate and preserve the call route",function()
    local lead,peer,c=hiddenTeam()
    c.channel="Group"
    c.order=c.order..", Tamsin, Mirene, Faraday, Rana, Thalia, Nola, Arwen, Arion, Narcissa, Elodie"
    local title="Sunday's Team_A"
    assert(lead.ui.library("create",title,c).ok)
    local review=lead.ui.sync("previewPreset",title)
    assert(lead.ui.sync("sendPreset","Hidden UCS",review))
    lead.step(25)
    assert(#lead.frames==1 and #lead.frames[1]==174 and lead.ui.sync("view").queued==1)
    lead.step(1249)
    assert(#lead.frames==1)
    lead.step(1)
    assert(#lead.frames==2 and #lead.commands==0)
    peer.player.in_raid=false
    peer.step(1000)
    local function deliver()
        for i=2,1,-1 do peer.listener("Aldren",lead.frames[i],"lifeline") end
    end
    deliver()
    assert(not peer.ui.sync("view").presetOffer)
    assert(peer.ui.sync("trust","Aldren"))
    deliver()
    local item=assert(peer.ui.sync("view").presetOffer)
    assert(item.name==title and item.config.channel=="Group" and item.route=="Hidden UCS")
    assert(not peer.ui.snapshot().configured and not peer.ui.library("load",title).ok)
    assert(peer.ui.sync("importPreset",item.ticket,"My copy"))
    assert(peer.ui.library("load","My copy").config.channel=="Group")
    assert(not peer.ui.snapshot().configured and #peer.frames==0 and #peer.commands==0)
    assert(lead.ui.sync("sendPreset","Hidden UCS",review))
    lead.step(1300)
    assert(lead.ui.sync("view").queued==1 and #lead.frames==3)
    assert(lead.ui.sync("ucs",false) and not lead.listener)
    lead.step(2000)
    assert(lead.ui.sync("view").queued==0 and #lead.frames==3 and #lead.commands==0)
end)

test("missing, lost and rate-limited UCS never falls back to ordinary chat or retries casts",function()
    local lead,peer,c=hiddenTeam()
    c.follow=false
    assert(lead.ui.act("save",c))
    local old=clientFixture("Aldren")
    old.start()
    assert(old.ui.act("save",c))
    old.command("heal",old.ui.snapshot().token)
    assert(#old.commands==0 and not old.ui.sync("send","Hidden UCS",old.ui.sync("view").id))
    local id=lead.ui.sync("view").id
    assert(lead.ui.sync("send","Hidden UCS",id))
    for _,status in ipairs({"disabled","offline","joining","full","unavailable"}) do
        lead.ucs=status
        lead.step(1000)
        assert(lead.ui.snapshot().ucs==status and lead.ui.sync("view").queued==0)
        lead.command("heal",lead.ui.snapshot().token)
        assert(not lead.ui.sync("send","Hidden UCS",id) and #lead.frames==0 and #lead.commands==0)
    end
    lead.ucs,lead.refused="ready",true
    assert(lead.ui.sync("send","Hidden UCS",id))
    lead.step(1500)
    assert(#lead.frames==0 and #lead.commands==0 and lead.ui.sync("view").queued==0)
    lead.command("heal",lead.ui.snapshot().token)
    assert(#lead.commands==2 and lead.commands[2]=="/cast 4" and not lead.ui.snapshot().turn)
    lead.refused=false
    lead.step(5000)
    assert(#lead.frames==0 and #lead.commands==2 and #peer.commands==0)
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
    c.target,c.order,c.follow="Thorne","Liora, Aldren",false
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
    assert(f.ui.snapshot().mode=="Ready")
    local call=launchWithPeers(f)
    f.ui.room(c.channel,0)
    f.events.Lifeline6723heal("","Aldren","Other:2",call)
    assert(not f.ui.snapshot().turn)
    f.events.Lifeline6723heal("","Aldren","Cleric_room:4",call)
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

test("the full script separates visible calls from raid control through zoning",function()
    local a,b=clientFixture("Aldren"),clientFixture()
    for _,f in ipairs({a,b}) do f.addCustom() f.tankHere=true f.start() end
    local c=engine.defaults("Aldren")
    c.target,c.order="Thorne","Aldren, Liora"
    assert(c.channel=="Raid" and c.follow and a.ui.act("save",c))
    assert(a.ui.sync("send","Hidden UCS",a.ui.sync("view").id))
    a.step(500)
    b.listener("Aldren",a.frames[1],"lifeline")
    local offer=assert(b.ui.sync("view").offer)
    assert(b.ui.sync("accept",offer.ticket,{follow=true,live=true}))
    a.listener("Liora",b.frames[1],"lifeline")
    local token=a.ui.snapshot().token
    local function now(f) return f.ui.sync("live") end
    assert(a.ui.sync("permissions",now(a).token,{access="Coordinator",failover=true,allowTank=true,allowDelay=true}))
    b.listener("Aldren",a.frames[2],"lifeline")
    a.player.in_zone=false
    a.step(500)
    b.step(15500)
    assert(now(b).canTank and now(b).failoverReason=="No contact")
    local swap={field="target",value="Mira",fromTarget=true}
    b.player.target_id,b.targetName=42,"Mira"
    assert(b.ui.sync("previewLive",now(b).token,swap)=="/rsay Tank swap  Thorne to Mira")
    -- No intervening half-second pulse. The click must re-read the actual PC.
    b.targetName="Thorne"
    assert(not b.ui.sync("adjust",now(b).token,swap))
    b.targetName,b.targetType="Mira","NPC"
    assert(not b.ui.sync("adjust",now(b).token,swap))
    b.targetType,b.observed="PC",7
    assert(not b.ui.sync("adjust",now(b).token,swap))
    b.observed=nil
    assert(#b.frames==1 and #b.commands==0 and now(b).target=="Thorne")
    assert(b.ui.sync("adjust",now(b).token,swap))
    a.player.zone_id,a.player.in_zone=7,true
    a.step(15500)
    assert(a.frames[3]:match("^L1 %x+ H "))
    b.listener("Aldren",a.frames[3],"lifeline")
    assert(not now(b).canTank and b.frames[3]:match("^L1 %x+ R "))
    a.listener("Liora",b.frames[3],"lifeline")
    assert(now(a).target=="Mira" and a.ui.snapshot().token==token and #a.commands+#b.commands==0)
    a.targetName="Mira"
    assert(b.ui.snapshot().mode=="Ready")
    launch(a,b)
    a.command("heal",token)
    assert(#a.commands==3 and a.commands[1]=="/target id 42" and a.commands[2]=="/cast 4")
    assert(a.commands[3]:match("^/rsay Healing Mira %- Liora next in 3%.0s %[%x+%-%d+%]$"))
    b.listener("Aldren",a.frames[4],"lifeline")
    assert(b.ui.snapshot().turn and #b.commands==0)
    a.leader,b.leader=2,2
    a.step(1000) b.step(1000)
    assert(not now(a).active and not now(b).active and b.ui.snapshot().tank=="Thorne")
end)

print(count .. " host checks passed")
