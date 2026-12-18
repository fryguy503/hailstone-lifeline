-- The only notification endpoint in this test is a recorded local command.
local engine=dofile("lifeline/engine.lua")
engine.presets=dofile("lifeline/presets.lua")
local notifications=dofile("lifeline/alerts.lua")
local connect=dofile("lifeline/sync.lua")
local start=dofile("tests/start_chain.lua")
local count=0
local function test(name,fn)
    fn()
    count=count+1
    print("ok",name)
end
local function client(me,options)
    local f={me=me,online=true,installed=true,service="v1:ready",ms=0,commands={},chat={},probes=0,prefs=options}
    function f.now() return f.ms end
    function f.present() return f.online end
    function f.loadAlerts() return f.prefs end
    function f.saveAlerts(data)
        if f.deny then return false end
        f.prefs=data
        return true
    end
    function f.canSend() return true end
    function f.cast() error("Unexpected cast") end
    function f.send(line) f.chat[#f.chat+1]=line return true end
    function f.save(data) f.saved=data return true end
    local mq={TLO={SentinelNotify={}}}
    function mq.TLO.Plugin(name)
        f.probes=f.probes+1
        assert(name=="sentinel")
        if f.blocked then error("Blocked") end
        return {IsLoaded=function() return f.installed end}
    end
    function mq.TLO.SentinelNotify.Status() assert(f.installed) return f.service end
    function mq.cmd(line)
        if f.fail then error("Service unloaded") end
        f.commands[#f.commands+1]=line
    end
    f.alerts=notifications(mq,f)
    local c=engine.defaults("Liora")
    c.target,c.order,c.backup,c.follow="Thorne","Liora, Aldren","Brom",true
    f.e=engine.new(f,c)
    f.e.alert=f.alerts.emit
    f.e.roster={liora={},aldren={},brom={}}
    f.link=connect(engine,f,f.e)
    function f.advance(ms) f.ms=f.ms+ms f.e.tick() end
    function f.expect(...)
        local expected={...}
        assert(#expected==#f.commands,table.concat(f.commands,", "))
        for i,value in ipairs(expected) do assert(f.commands[i]=="/sentinel notify lifeline "..value,f.commands[i]) end
    end
    return f
end

test("opt-in, independent settings and explicit previews",function()
    local f=client("Liora")
    start(engine,{f.e,f.chat})
    f.advance(4500)
    assert(f.probes==0 and #f.commands==0 and #f.chat==0)
    local action=f.alerts.action
    assert(not action("test") and not action("save",{enabled=true,style="foo"}))
    assert(action("save",{enabled=true,style="chime",sync=false}))
    assert(f.prefs.enabled and not f.prefs.sync and not f.saved)
    assert(action("test") and not action("test"))
    f.deny=true
    assert(not action("save",{enabled=false,style="voice"}) and action("view").prefs.enabled)
    assert(not f.alerts.emit("offer","Liora"))
    assert(not f.alerts.emit("foo","Liora"))
    for _,subject in ipairs({"/cast","Aldren /say",string.rep("a",33),"$" .. "{Me.Name}"}) do
        assert(not f.alerts.emit("turn",subject))
    end
    f.expect("test chime -")
end)

test("unavailable, old, blocked, paused and unloaded services stay silent without replay",function()
    local f=client("Liora",{enabled=true})
    local signal=f.alerts.emit
    assert(f.alerts.action("view").status=="ready")
    f.installed=false
    assert(not signal("turn","Thorne"))
    f.installed=true
    for _,status in ipairs({"v1:paused","v1:unavailable","v2:ready","",false}) do
        f.service=status
        assert(not signal("turn","Thorne"))
    end
    f.service,f.blocked="v1:ready",true
    assert(not signal("turn","Thorne"))
    f.blocked,f.online=false,false
    assert(not signal("turn","Thorne"))
    f.online,f.fail=true,true
    assert(not signal("turn","Thorne"))
    f.fail=false
    f.advance(2000)
    f.expect()
    assert(signal("turn","Thorne"))
    f.installed=false
    f.advance(2000)
    assert(not signal("missed","Mira") and f.alerts.action("view").status=="absent")
    f.expect("turn banner Thorne")
end)

test("local turn, one warning and missed deadline survive pause and compact display",function()
    local f=client("Liora",{enabled=true,style="voice"})
    f.e.act("compact")
    start(engine,{f.e,f.chat})
    f.advance(1500)
    f.e.act("run")
    f.advance(5000)
    f.e.act("run")
    f.advance(500)
    f.e.snapshot()
    f.advance(900)
    f.advance(100)
    f.advance(50000)
    f.e.snapshot()
    f.expect("turn voice Thorne","due voice Thorne","missed voice Liora")
    assert(f.e.mode=="Missed" and #f.chat==0)
    f.e.act("mark")
    f.advance(3001)
    f.expect("turn voice Thorne","due voice Thorne","missed voice Liora","missed voice Aldren")
end)

test("backup notification follows explicit cover and disabled categories stay quiet",function()
    local f=client("Brom",{enabled=true,timing=false})
    local lead=client("Liora")
    start(engine,{lead.e,lead.chat},{f.e,f.chat})
    assert(f.e.mode=="Standby")
    lead.e.act("cover")
    f.e.receive("Liora","Raid",lead.chat[1]:sub(7))
    f.expect()
    f.e.act("acceptCover",f.e.snapshot().pendingCover.id)
    f.advance(2100)
    f.advance(1200)
    f.expect("cover banner Thorne")
    assert(#f.chat==1 and f.chat[1]:find("/rsay Cover ",1,true)==1 and f.e.mode=="Missed")
    local other=client("Liora",{enabled=true,turn=false,timing=false,support=false})
    start(engine,{other.e,other.chat})
    other.advance(2500)
    other.advance(1000)
    other.expect()
end)

test("opt-in readiness cues distinguish a backup request from its confirmation",function()
    local prefs={enabled=true,coordination=true,turn=false,support=false}
    local lead,backup=client("Liora",prefs),client("Brom",prefs)
    lead.e.act("run")
    backup.e.receive("Liora","Raid",table.remove(lead.chat):sub(7))
    backup.e.act("reply",backup.e.snapshot().check.id,"Not ready")
    lead.e.receive("Brom","Tell next",table.remove(backup.chat):match("^/tell Liora (.+)$"))
    lead.expect("declined banner Brom")
    backup.expect("check banner Liora")
    lead.e.act("reset")
    start(engine,{lead.e,lead.chat},{backup.e,backup.chat})
    lead.e.act("cover")
    backup.e.receive("Liora","Raid",lead.chat[1]:sub(7))
    backup.expect("check banner Liora","requested banner Liora")
    backup.e.act("acceptCover",backup.e.snapshot().pendingCover.id)
    lead.e.receive("Brom","Raid",backup.chat[1]:sub(7))
    lead.expect("declined banner Brom","confirmed banner Brom")
end)

test("only matching handoffs and emergencies produce local cues, never a chat reply",function()
    local f=client("Aldren",{enabled=true,style="chime"})
    local sender=client("Liora")
    start(engine,{sender.e,sender.chat},{f.e,f.chat})
    local sos=sender.e.draft("sos").chat:match("^/rsay (.+)$")
    local call=sender.e.draft("heal").chat:match("^/rsay (.+)$")
    assert(sos=="Extra heals needed on Thorne")
    assert(f.e.mode=="Ready")
    f.e.receive("Liora","Group",sos)
    f.e.receive("Mira","Raid",sos:gsub("Liora","Mira"))
    f.e.receive("Liora","Raid",sos.." /say wrong")
    f.expect()
    f.e.receive("Liora","Raid",sos)
    f.e.receive("Liora","Raid",sos)
    assert(f.e.snapshot().active=="Liora")
    f.e.receive("Liora","Raid",call)
    f.e.receive("Liora","Raid",call)
    f.expect("sos chime Thorne","turn chime Thorne")
    assert(#f.chat==0 and f.e.snapshot().turn)
end)

test("only valid offers and a full ready roster notify, plans never carry preferences",function()
    local lead=client("Liora",{enabled=true})
    local peer=client("Aldren",{enabled=true,style="voice"})
    local action=lead.link.action
    assert(action("send","Raid",action("view").id))
    lead.link.pulse()
    local line=lead.chat[1]:match("%[LL .+$")
    peer.link.receive("Liora","Raid",line.."x")
    peer.expect()
    peer.link.receive("Liora","Raid",line)
    peer.link.receive("Liora","Raid",line)
    peer.expect("offer voice Liora")
    assert(not peer.saved and #peer.chat==0)
    local item=peer.link.action("view").offer
    assert(peer.link.action("accept",item.ticket))
    assert(not peer.saved.alerts and not peer.saved.enabled and peer.prefs.style=="voice")
    assert(peer.link.action("ready",item.ticket))
    local ack=peer.chat[2]:match("%[LL .+$")
    lead.link.receive("Aldren","Tells",ack)
    lead.expect()
    lead.link.receive("Brom","Tells",ack)
    lead.advance(3000)
    lead.link.receive("Brom","Tells",ack)
    lead.expect("ready banner -")
end)
print(count.." Sentinel checks passed")
