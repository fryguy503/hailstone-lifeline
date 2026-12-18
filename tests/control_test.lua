-- Several independent Lua clients. Only explicit delivery connects their mock UCS links.
local engine=dofile("lifeline/engine.lua")
engine.presets=dofile("lifeline/presets.lua")
local link=dofile("lifeline/sync.lua")
local control=dofile("lifeline/control.lua")
local start=dofile("tests/start_chain.lua")
local checks=0
local function test(label,fn)
    local ok,err=pcall(fn)
    assert(ok,label.." / "..tostring(err))
    checks=checks+1
    print("ok",label)
end
local function client(who,preset,channel)
    local h={me=who,ms=100,frames={},lines={},casts={},saves=0,leader="liora",members={},
        ucsScope="raid",ucsCustom=true,ucsAudience="LLRaid1234",ucsMode="Auto raid"}
    for _,n in ipairs({"Liora","Mira","Quinn","Dara","Aldren","Tara","Thorne","Brom","Vera","Juno","Lane"}) do
        h.members[n:lower()]=n
    end
    function h.now() return h.ms end
    function h.epoch() return 1234567890 end
    function h.raidLeader() return h.leader end
    function h.raidMember(n) return h.members[n:lower()] end
    function h.raidTank(n) if n~=h.notHere then return h.raidMember(n) end end
    function h.raidDead() return h.down end
    function h.raidLinkdead() return h.linkdead end
    function h.ucsStatus() return h.offline and "offline" or "ready" end
    function h.canSend() return not h.offline end
    function h.present() return not h.away end
    function h.resolve(room) if room=="@HealTeam" then return "/6" end end
    function h.send(line) h.lines[#h.lines+1]=line return true end
    function h.sendUcs(frame)
        assert(#frame<=180 and not frame:find("[^ -~]"))
        if h.refuse or h.offline then return false end
        h.frames[#h.frames+1]=frame
        return true
    end
    function h.cast(spell,aim,target) h.casts[#h.casts+1]=target return true end
    function h.save(c) h.saved=c h.saves=h.saves+1 return true end
    local c=engine.defaults(who)
    c.target,c.order,c.backup,c.second="Thorne","Liora, Mira, Quinn, Aldren","Brom","Vera"
    if channel then c.channel=channel end
    if preset then c=assert(engine.presets.apply(c,preset)) end
    h.state=engine.new(h,c)
    h.state.roster=h.members
    h.sync=link(engine,h,h.state,nil,control)
    h.act=h.sync.action
    function h.view() return h.act("live") end
    function h.pulse(dt) h.ms=h.ms+(dt or 1500) h.sync.pulse() end
    function h.accept(live)
        local v=assert(h.act("view").offer)
        assert(v.live)
        return h.act("accept",v.ticket,{live=live,follow=true})
    end
    function h.adjust(k,v) return h.act("adjust",h.view().token,{field=k,value=v}) end
    function h.permit(mode,list,failover,tank,delay)
        return h.act("permissions",h.view().token,{access=mode,delegates=list or "",failover=failover==true,
            allowTank=tank~=false,allowDelay=delay~=false})
    end
    function h.receive(sender,frame)
        if frame:match("^L1 ") then h.sync.liveReceive(sender,frame)
        else h.sync.receive(sender,engine.hidden,frame) end
    end
    function h.flush(...)
        for _,frame in ipairs(h.frames) do
            for _,peer in ipairs({...}) do peer.receive(who,frame) end
        end
        h.frames={}
    end
    function h.share(...)
        assert(h.act("send",engine.hidden,h.act("view").id))
        for _=1,h.act("view").queued do h.pulse() end
        h.flush(...)
    end
    return h
end
local function pair(preset,channel)
    local a,b=client("Liora",preset,channel),client("Mira")
    a.share(b)
    assert(b.accept(true))
    b.flush(a)
    assert(a.view().canManage and not b.view().canManage and a.view().active and b.view().active)
    return a,b
end

test("single quiet channel, independent visible call and no double handoff or SOS",function()
    for _,channel in ipairs({"Raid","@HealTeam"}) do
        local a,b=pair(nil,channel)
        local alerts=0
        b.state.alert=function(kind) if kind=="sos" then alerts=alerts+1 end end
        start(engine,{a.state,a.lines},{b.state,b.lines})
        assert(b.state.mode=="Ready")
        local token=a.state.snapshot().token
        assert(#a.lines==0 and #b.lines==0)
        a.state.act("heal",token)
        assert(#a.casts==1 and a.casts[1]=="Thorne" and #a.lines==1 and #a.frames==1)
        local prefix=channel=="Raid" and "/rsay " or "/6 "
        assert(a.lines[1]:match("^"..prefix.."Healing Thorne %- Mira next in 3%.0s %[%x+%-0%]$"))
        a.flush(b)
        assert(b.state.snapshot().active=="Mira")
        b.state.receive("Liora",channel,a.lines[1]:sub(#prefix+1))
        assert(b.state.snapshot().active=="Mira" and #b.casts==0)
        a.state.act("sos",token)
        b.state.receive("Liora",channel,a.lines[2]:sub(#prefix+1))
        a.flush(b)
        assert(alerts==1 and #a.casts==1 and #b.casts==0)
    end
end)
test("live tank and delay preserve approved buttons, current countdown and saved plan",function()
    local a,b=pair()
    local token=b.state.snapshot().token
    start(engine,{a.state,a.lines},{b.state,b.lines})
    b.state.receive("Liora","Raid",a.state.draft("heal").chat:sub(7))
    b.pulse(900)
    local before=b.state.snapshot()
    assert(not b.adjust("target","Vera") and not b.permit("Everyone"))
    local stale=a.view().token
    assert(a.adjust("target","Vera"))
    assert(not a.act("adjust",stale,{field="target",value="Juno"}))
    assert(a.adjust("delay",2.4))
    a.flush(b)
    local s=b.state.snapshot()
    assert(s.active==before.active and s.mode=="Running" and s.left==before.left and s.duration==before.duration)
    assert(s.tank=="Vera" and s.token==token and s.gaps[1]==2.4 and s.cycle==9.6)
    assert(b.saved.target=="Thorne" and b.saved.interval==3 and b.saves==1)
    assert(#a.casts==0 and #b.casts==0 and #a.lines==0 and #b.lines==0)
    b.state.act("heal",token)
    assert(b.state.snapshot().left==2400)
    assert(#b.casts==1 and b.casts[1]=="Vera" and b.lines[1]:find("2.4s",1,true))
    assert(b.act("leaveLive",b.view().token))
    assert(not b.view().active and b.state.snapshot().tank=="Thorne" and b.state.snapshot().mode=="Stopped")
end)
test("quick swaps require the reviewed living target at the time of confirmation",function()
    local a,b=pair()
    local token=a.view().token
    local delta={field="target",value="Vera",fromTarget=true,announce=true}
    assert(not a.act("previewLive",token,delta))
    local target="Vera"
    function a.currentTarget() return target end
    delta.reviewed=assert(a.act("previewLive",token,delta))
    target="Brom"
    assert(not a.act("adjust",token,delta) and a.view().message:find("Target changed"))
    target,a.notHere="Vera","Vera"
    assert(not a.act("adjust",token,delta))
    assert(#a.frames==0 and #a.lines==0 and a.view().target=="Thorne")
    a.notHere=nil
    assert(a.act("adjust",token,delta))
    assert(#a.frames==1 and #a.lines==1 and a.lines[1]==delta.reviewed)
    a.flush(b)
    assert(b.view().target=="Vera" and #b.lines==0 and #a.casts+#b.casts==0)
end)
test("only opted-in recipients participate; observers help without changing their own chain",function()
    local a,b,o=client("Liora"),client("Mira"),client("Dara")
    a.share(b,o)
    assert(b.accept(false) and not b.view().active)
    assert(not o.act("view").offer and not o.act("observe","stale"))
    assert(o.act("observe",o.view().invitation.ticket) and o.view().observer)
    o.frames={}
    assert(not o.adjust("delay",2))
    assert(a.permit("Everyone"))
    a.flush(b,o)
    assert(o.adjust("target","Vera"))
    o.flush(a,b)
    assert(a.state.snapshot().tank=="Vera" and b.state.snapshot().tank=="Thorne")
    assert(o.state.snapshot().tank=="Thorne" and o.saves==0 and not o.view().canManage)
    assert(a.act("leaveLive",a.view().token))
    a.flush(o)
    assert(not o.view().active)
end)
test("delegation, revocation, action locks, membership, replay and rejected submissions",function()
    local a,b=pair()
    for _,list in ipairs({"","Mira, Mira","Liora","Stranger","Mira, Quinn, Tara, Dara","/cast"}) do
        assert(not a.permit("Delegates",list))
    end
    assert(a.permit("Delegates","Mira, Tara",false,true,false))
    local grant=a.frames[1]
    b.receive("Quinn",grant)
    assert(not b.view().canTank)
    a.flush(b)
    assert(b.view().canTank and not b.view().canDelay and b.view().role=="Delegate")
    assert(not b.adjust("delay",2.5) and not a.adjust("delay",2.5))
    b.notHere="Vera"
    assert(not b.adjust("target","Vera"))
    b.notHere=nil
    b.refuse=true
    assert(not b.adjust("target","Vera") and b.view().target=="Thorne")
    b.refuse=false
    assert(b.adjust("target","Vera"))
    local frame=b.frames[1]
    for _,actor in ipairs({"Quinn","Nobody","Mira "}) do a.receive(actor,frame) end
    a.members.mira=nil
    a.receive("Mira",frame)
    a.members.mira="Mira"
    assert(a.view().target=="Thorne")
    b.flush(a)
    assert(a.view().target=="Vera")
    assert(a.permit("Coordinator","",false,false,true))
    a.flush(b)
    b.receive("Liora",grant)
    assert(not b.adjust("target","Juno") and not a.adjust("target","Juno"))
    assert(a.adjust("delay",3.5))
    a.receive("Mira",frame)
    assert(a.view().target=="Vera" and a.view().delay==3.5 and #a.casts==0)
end)
test("paired, uneven, continuous, alternating and relay timing safeguards",function()
    for _,preset in ipairs({"Staggered CCH","Paired CCH","No downtime CCH","Alternating tanks","Call relay"}) do
        local a,b=pair(preset)
        if preset=="Alternating tanks" then
            assert(not a.adjust("second","Thorne") and not a.adjust("target","Vera"))
            assert(a.adjust("second","Juno"))
        else assert(not a.adjust("second","Juno")) end
        assert(not a.adjust("delay",0.1) and not a.adjust("delay",60.1) and not a.adjust("delay",2.25))
        if preset=="Staggered CCH" then assert(not a.adjust("delay",60)) end
        if preset=="Call relay" then assert(not a.adjust("delay",4)) else assert(a.adjust("delay",4)) end
        a.flush(b)
        local s=b.state.snapshot()
        if preset=="Alternating tanks" then assert(s.targets[2]=="Juno" and s.targets[3]=="Thorne") end
        if preset=="Paired CCH" then assert(s.lane==2 and #s.order==2) end
        if preset=="Staggered CCH" then assert(s.gaps[1]==4 and s.gaps[2]==5) end
        if preset=="No downtime CCH" then assert(s.cycle==16 and s.warning:find("Live")) end
        assert(#b.casts==0 and #b.lines==0)
    end
end)

test("normal lead heartbeat closes temporary death and link-dead access on recovery",function()
    local a,b=pair()
    b.pulse(30000)
    assert(not b.view().canTank)
    assert(a.permit("Coordinator","",true))
    a.flush(b)
    b.linkdead=true b.pulse(500)
    assert(b.view().failoverReason=="Linkdead" and b.view().canDelay)
    b.linkdead=nil b.pulse(500)
    assert(not b.view().canDelay)
    a.down=true a.pulse(500)
    assert(#a.frames==1)
    local down=a.frames[1]
    a.flush(b)
    assert(b.view().dead and b.view().canTank and not b.view().canManage)
    assert(b.adjust("target","Vera"))
    b.flush(a)
    assert(a.view().target=="Vera")
    local ticket=b.view().token
    a.down=false a.pulse(500)
    a.flush(b)
    b.receive("Liora",down)
    assert(not b.view().canTank and not b.act("adjust",ticket,{field="delay",value=4}))
    assert(#a.lines==0 and #b.lines==0 and #a.casts==0 and #b.casts==0)
end)
test("zoning, missed heartbeats, takeover and return with changed targets",function()
    local a,b=pair()
    assert(a.permit("Coordinator","",true))
    a.flush(b)
    a.pulse(5000)
    local previous=a.frames[1]
    a.flush(b)
    a.sync.leave()
    a.leader=nil
    a.pulse(1000)
    b.pulse(14999)
    assert(not b.view().canTank and b.view().grace==1 and not b.adjust("target","Vera"))
    b.pulse(501)
    b.receive("Liora",previous)
    assert(b.view().canTank and b.view().failoverReason=="No contact")
    assert(b.adjust("target","Vera") and b.adjust("delay",2.7))
    b.frames={} -- UCS cannot deliver these to the zoning coordinator.
    a.leader="liora"
    a.pulse(15500)
    a.flush(b)
    assert(not b.view().canTank and #b.frames==1)
    b.flush(a)
    assert(a.view().target=="Vera" and a.view().delay==2.7 and a.view().canManage)
    a.pulse(500)
    a.flush(b)
    assert(b.view().target=="Vera" and not b.view().canDelay)
    assert(#a.casts+#b.casts==0)
end)
test("lost local UCS never grants authority; fresh grace after reconnect",function()
    local a,b=pair()
    assert(a.permit("Coordinator","",true))
    a.flush(b)
    b.offline=true b.pulse(18000)
    assert(not b.view().canDelay and not b.adjust("delay",4))
    b.offline=false b.pulse(1500)
    assert(not b.view().canDelay)
    b.members.liora=nil
    b.pulse(15000)
    assert(b.view().canDelay and b.adjust("delay",4))
    b.leader="someoneelse" b.pulse(500)
    assert(not b.view().active and b.state.snapshot().gaps[1]==3)
end)
test("refresh restores missed changes and handles simultaneous reviews consistently",function()
    local a,b=pair()
    assert(a.permit("Everyone"))
    a.flush(b)
    assert(a.adjust("target","Vera") and b.adjust("delay",4.5))
    local first=b.frames[1]
    a.flush(b) b.flush(a)
    assert(a.view().target==b.view().target and a.view().delay==b.view().delay)
    assert(a.adjust("target","Juno"))
    a.frames={}
    assert(b.act("refreshLive",b.view().token))
    b.flush(a)
    a.pulse() a.pulse()
    a.flush(b)
    assert(b.view().target=="Juno")
    a.receive("Mira",first)
    assert(a.view().target=="Juno" and #a.casts==0)
end)
test("plan replacement, observer rejoin, departed delegates and stale frames",function()
    local a,b,o=client("Liora"),client("Mira"),client("Tara")
    a.share(b,o)
    assert(b.accept(true) and o.act("observe",o.view().invitation.ticket))
    assert(a.permit("Delegates","Tara, Dara"))
    b.members.dara=nil
    a.flush(b,o)
    assert(b.view().access=="Delegates")
    local old=o.view().token
    assert(a.adjust("target","Vera"))
    local frame=a.frames[1]
    a.flush(b,o)
    local c=engine.defaults("Liora")
    c.target,c.order="Juno","Liora, Mira"
    assert(a.state.act("save",c))
    assert(a.frames[1]:match(" X$"))
    a.frames={} -- missed explicit shutdown, new offer must still supersede it
    a.share(b,o)
    assert(not o.view().active and not b.view().active)
    assert(b.accept(true) and o.act("observe",o.view().invitation.ticket))
    assert(not o.act("adjust",old,{field="target",value="Vera"}))
    for _,line in ipairs({frame,frame.."/cast 1",string.rep("X",181),"L1 ffffffff U 0 1 123 target Vera"}) do
        b.receive("Liora",line)
    end
    assert(b.view().target=="Juno" and #b.casts+#b.lines==0)
end)
test("announce only the reviewed text, once, on the selected visible channel",function()
    for _,route in ipairs({"Raid","@HealTeam"}) do
        local a,b=pair(nil,route)
        local delta={field="target",value="Vera",announce=true}
        local token=a.view().token
        local expected=(route=="Raid" and "/rsay" or "/6").." Tank swap  Thorne to Vera"
        delta.reviewed=a.act("previewLive",token,delta)
        assert(delta.reviewed==expected and #a.lines+#a.frames==0)
        a.refuse=true
        assert(not a.act("adjust",token,delta) and #a.lines==0)
        a.refuse=nil
        delta.reviewed="/cast 1"
        assert(not a.act("adjust",token,delta) and #a.lines+#a.frames==0)
        delta.reviewed=expected
        if route=="@HealTeam" then
            local old=a.resolve
            a.resolve=function() return "/8" end
            assert(not a.act("adjust",token,delta) and #a.lines+#a.frames==0)
            a.resolve=old
        end
        assert(a.act("adjust",token,delta) and a.lines[1]==expected)
        a.flush(b)
        assert(b.view().target=="Vera" and #b.lines+#b.frames==0)
        assert(not a.act("adjust",token,delta) and #a.lines==1)
    end
    local a=pair(nil,"Silent")
    assert(not a.view().noticeRoute)
    assert(not a.act("adjust",a.view().token,{field="delay",value=2,announce=true,reviewed="/rsay X"}))
    assert(#a.frames+#a.lines==0)
end)
print(checks.." raid control checks passed")
