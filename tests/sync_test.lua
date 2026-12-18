-- Standalone simulated clients. Only the explicit distribution and reply actions may send chat.
local engine = dofile("lifeline/engine.lua")
engine.presets = dofile("lifeline/presets.lua")
local connect = dofile("lifeline/sync.lua")
local makeLibrary = dofile("lifeline/library.lua")
local count = 0
local function test(title, check)
    check()
    print("ok - "..title)
    count = count + 1
end

local function plan(preset)
    local c = engine.defaults("Liora")
    c.order, c.backup = "Liora, Mira, Aldren, Tamsin", "Brom"
    c.target, c.second = "Thorne", "Vera"
    c.groups, c.other = "PrivateGroups", "PrivateNotes"
    c.follow, c.compact = true, true
    return assert(engine.presets.apply(c,preset or "Even CCH"))
end

local function client(me, config)
    local h = {me=me, ms=100, out={}, saves=0, notices=0}
    function h.now() return h.ms end
    function h.present() return not h.zoning end
    function h.canSend(route) return h.blocked ~= route end
    function h.cast() error("Sync must never cast") end
    function h.send(line)
        assert(line:find("[LL SY1] ",1,true) and not line:find("[\r\n]"))
        assert(not line:find("/lifeline",1,true) and not line:find("/cast",1,true))
        if h.muted then return false end
        h.out[#h.out+1] = line
        return true
    end
    function h.save(c)
        if h.readOnly then return false end
        h.saved, h.saves = c, h.saves + 1
        return true
    end
    function h.loadLibrary() return h.savedPresets or {} end
    function h.saveLibrary(entries)
        if h.readOnly then return false end
        h.savedPresets=entries
        return true
    end
    function h.notify() h.notices = h.notices + 1 end
    h.state = engine.new(h,config)
    h.state.roster = {liora={},mira={},brom={},aldren={},tamsin={}}
    h.library = makeLibrary(engine,h)
    h.sync = connect(engine,h,h.state,h.library)
    h.act = h.sync.action
    function h.view() return h.act("view") end
    function h.row(who)
        for _,r in ipairs(h.view().rows) do if r.name == who then return r end end
        error("Missing board row for "..who)
    end
    function h.receive(sender,route,body)
        local saves, sent, rev = h.saves, #h.out, h.state.revision
        local libraryRev=h.library.revision
        h.sync.receive(sender,route,body)
        assert(h.saves == saves and #h.out == sent and h.state.revision == rev)
        assert(h.library.revision==libraryRev)
    end
    return h
end

local function body(line)
    local b = assert(line:match("%[LL SY1%] .+$"))
    assert(#b <= 232 and not b:find("Private"))
    return b
end
local function share(h,route,who)
    local start = #h.out
    assert(h.act("send",route,h.view().id),h.view().message)
    assert(#h.out == start and h.view().queued > 0)
    local lines = {}
    local destination = ({Tells="/tell "..(who or "Mira").." ",Raid="/rsay ",Group="/gsay "})[route]
        or route:match("^/%d+ ")
    local queued = h.view().queued
    for _=1,queued do
        h.ms = h.ms + 1500
        if h.view().channel then h.act("channel",route) else h.sync.pulse() end
        local line = h.out[#h.out]
        if line:sub(1,#destination)==destination then lines[#lines+1] = body(line) end
    end
    assert(#h.out-start == queued and h.view().queued == 0 and #lines > 0)
    return lines
end
local function deliver(peer,route,lines)
    for _,line in ipairs(lines) do peer.receive("Liora",route,line) end
    return peer.view().offer
end

test("tells address each assigned healer and backup, then require review and explicit readiness",function()
    local lead,peer = client("Liora",plan()),client("Mira")
    assert(lead.row("Liora").status=="Local" and lead.row("Mira").status=="Unsent")
    local lines = share(lead,"Tells")
    assert(#lead.out == #lines*4 and lead.row("Brom").status=="Pending")
    for i,who in ipairs({"Mira","Aldren","Tamsin","Brom"}) do
        assert(lead.out[(i-1)*#lines+1]:match("^/tell "..who.." "))
    end
    local o = assert(deliver(peer,"Tells",lines))
    assert(o.sender=="Liora" and o.route=="Tells" and o.slot.role=="#2" and o.slot.next=="Aldren")
    assert(o.slot.offset==3 and o.slot.target=="Thorne" and peer.state.inbox=="Liora")
    assert(o.drafts[1].chat:find("Healing Thorne %- Aldren next"))
    assert(o.drafts[1].line ~= lead.state.draft("heal").line)
    assert(#o.drafts==3 and o.drafts[2].line:find("/lifeline skip ") and o.drafts[3].line:find("/lifeline sos "))
    assert(not peer.state.snapshot().configured and peer.notices==1)
    assert(not peer.act("accept","wrong") and not peer.act("ready",o.ticket))
    assert(not peer.act("decline","wrong") and #peer.out==0 and peer.saves==0)
    assert(peer.act("accept",o.ticket))
    assert(not peer.view().offer and not peer.state.inbox and peer.saves==1 and #peer.out==1)
    assert(not peer.saved.follow and not peer.saved.compact and peer.state.snapshot().mode=="Stopped")
    assert(peer.state.draft("heal").line==o.drafts[1].line and peer.view().id==lead.view().id)
    local ack = body(peer.out[1])
    assert(peer.out[1]:match("^/tell Liora ") and ack:match(" Accepted$"))
    for _,bad in ipairs({ack:gsub("Liora","Other"),ack:gsub(o.id,"00000000"),ack.." extra","[LL SY1] A"}) do
        lead.receive("Mira","Tells",bad)
    end
    lead.receive("Unknown","Tells",ack)
    lead.receive("Mira","Raid",ack)
    assert(lead.row("Mira").status=="Pending")
    lead.receive("Mira","Tells",ack)
    assert(lead.row("Mira").status=="Accepted" and lead.row("Brom").status=="Pending")
    assert(peer.act("ready",o.ticket) and peer.view().accepted.ready)
    lead.receive("Mira","Tells",body(peer.out[2]))
    lead.receive("Mira","Tells",ack)
    assert(lead.row("Mira").status=="Ready")
    local version = lead.view().version
    share(lead,"Raid")
    assert(lead.view().version == version and lead.row("Mira").status=="Ready")
end)

test("broadcast offers are personalized, decline keeps local plan, acceptance preserves local notes",function()
    local lead,peer,backup = client("Liora",plan()),client("Mira",plan()),client("Brom")
    local localPlan=plan()
    localPlan.groups, localPlan.other, localPlan.target = "Group four","Watch cures","Willow"
    assert(peer.state.act("save",localPlan))
    local lines=share(lead,"Raid")
    local b=assert(deliver(backup,"Raid",lines))
    assert(b.slot.role=="Cover" and b.drafts[1].label:find("Cover"))
    assert(not deliver(client("Outside"),"Raid",lines))
    local o=assert(deliver(peer,"Raid",lines))
    assert(o.config.groups=="" and o.config.other=="" and o.drafts[1].line~=b.drafts[1].line)
    assert(peer.act("decline",o.ticket) and peer.state.config.target=="Willow" and peer.saves==1)
    lead.receive("Mira","Tells",body(peer.out[1]))
    assert(lead.row("Mira").status=="Declined" and not peer.act("accept",o.ticket))
    o=assert(deliver(peer,"Group",share(lead,"Group")))
    peer.readOnly=true
    assert(not peer.act("accept",o.ticket,true) and peer.view().offer and #peer.out==1)
    peer.readOnly=false
    assert(peer.act("accept",o.ticket,true) and peer.saved.follow)
    assert(peer.saved.groups=="Group four" and peer.saved.other=="Watch cures" and peer.saved.target=="Thorne")
    assert(not peer.act("accept",o.ticket,true) and peer.saves==2)
end)

test("sender trust, group membership, channel names and local channel numbers",function()
    local lead,peer = client("Liora",plan()),client("Mira")
    local lines=share(lead,"/10 Heals")
    peer.state.roster={}
    assert(not deliver(peer,"/2 Heals",lines) and not deliver(peer,"Tells",lines))
    assert(not peer.act("trust","Liora /say hi") and peer.act("trust","Aldren"))
    assert(not deliver(peer,"Group",lines))
    assert(peer.act("trust","liora"))
    local o=assert(deliver(peer,"/2 Heals",lines))
    assert(o.route=="/2 Heals")
    assert(peer.act("trust","") and not peer.view().offer)
    assert(deliver(peer,"Group",lines))
    assert(lead.act("send","/10 Heals",lead.view().id))
    lead.ms=lead.ms+2000
    lead.sync.pulse()
    assert(lead.view().queued>0 and lead.view().channel=="/10 Heals")
    lead.act("channel","/10 Other")
    assert(lead.view().queued==0 and #lead.out==#lines)
    for _,route in ipairs({"/0 Heals","/11 Heals","/01 Heals","/1","/2 A /say x","Unknown"}) do
        assert(not lead.act("send",route,lead.view().id))
    end
end)

local function longPlan()
    local c=plan("No downtime CCH")
    c.order=c.order..", Helena, Camellia, Oriole, Marigold, Solana, Anemone, Briar, Olive, Primrose, Cassia"
    c.cast,c.recovery,c.recast,c.buffer=10,2.5,3,0.2
    return c
end
test("multipart reassembly tolerates reordering and duplicates while rejecting mixed routes and damage",function()
    local lead,peer = client("Liora",longPlan()),client("Mira")
    local lines=share(lead,"Raid")
    assert(#lines==2)
    peer.receive("Liora","Group",lines[1])
    peer.receive("Liora","Raid",lines[2])
    assert(not peer.view().offer)
    peer.ms=peer.ms+31000
    peer.receive("Liora","Raid",lines[1])
    assert(not peer.view().offer)
    local damaged=lines[1]:gsub("Thorne","Thorna")
    peer.receive("Liora","Raid",damaged)
    peer.receive("Liora","Raid",lines[2])
    assert(not peer.view().offer)
    peer.receive("Liora","Raid",damaged)
    assert(not peer.view().offer)
    peer.receive("Liora","Raid",lines[2])
    peer.receive("Liora","Raid",lines[2])
    local o=assert(deliver(peer,"Raid",lines))
    assert(o.cycle==13.2 and o.config.recast==3 and o.config.buffer==0.2)
    deliver(peer,"Raid",lines)
    assert(peer.notices==1 and #peer.out==0 and peer.saves==0)
    peer.ms=peer.ms+181000
    assert(not peer.act("accept",o.ticket) and not peer.view().offer and not peer.state.inbox)
end)

test("invalid envelopes and noncanonical or command-bearing payloads cannot install actions",function()
    local lead,peer = client("Liora",plan()),client("Mira")
    local line=share(lead,"Raid")[1]
    local raw=assert(line:match(" 1/1 (.+)$"))
    peer.receive("Aldren","Raid",line)
    peer.receive("Liora /say","Raid",line)
    peer.receive("Liora","Raid",line:gsub("1/1","0/1"))
    peer.receive("Liora","Raid",line:gsub("1/1","1/8"))
    peer.receive("Liora","Raid",line:gsub("SY1","SY2"))
    peer.receive("Liora","Raid",line..string.rep("x",232))
    peer.receive("Liora","Raid","/lifeline heal 01234567")
    for _,bad in ipairs({"", "bad", raw.."|extra", raw:gsub("Mira","Liora"),raw:gsub("Thorne","1"),
        raw:gsub("3000","03000"),raw:gsub("Complete_Heal","/cast_1"),
        raw:gsub("Complete_Heal","$bad"),raw.."\n/say hi"}) do
        local msg=("[LL SY1] P Liora 1 %s 1/1 %s"):format(engine.tag(bad),bad)
        peer.receive("Liora","Raid",msg)
    end
    assert(not peer.view().offer and peer.notices==0 and #peer.out==0 and peer.saves==0)
end)

test("new revisions invalidate reviews, stale replies, ready reports and older buttons",function()
    local lead,peer = client("Liora",plan()),client("Mira")
    local old=share(lead,"Raid")
    local a=assert(deliver(peer,"Raid",old))
    assert(peer.act("accept",a.ticket))
    local c=plan()
    c.order,c.target="Mira, Tamsin, Aldren, Liora","Willow"
    assert(lead.state.act("save",c) and lead.view().updated)
    assert(lead.row("Mira").status=="Needs update" and not lead.act("send","Raid",a.id))
    local new=share(lead,"Raid")
    lead.receive("Mira","Tells",body(peer.out[1]))
    assert(lead.row("Mira").status=="Pending")
    local b=assert(deliver(peer,"Raid",new))
    assert(b.version>a.version and b.id~=a.id and b.slot.next=="Tamsin")
    assert(not peer.act("ready",a.ticket) and not peer.act("accept",a.ticket))
    assert(deliver(peer,"Raid",old).ticket==b.ticket)
    assert(peer.act("accept",b.ticket) and not deliver(peer,"Raid",old))
    assert(peer.state.draft("heal").line~=a.drafts[1].line)
    peer.state.act("heal",a.drafts[1].token)
    assert(#peer.out==2 and peer.state.snapshot().active=="Mira")
    assert(peer.state.act("save",plan()) and not peer.act("ready",b.ticket))
end)

test("explicit queue pacing, cancellation, channel loss, plan changes and zone transitions",function()
    local lead,peer=client("Liora",longPlan()),client("Mira")
    lead.blocked="Group"
    assert(not lead.act("send","Group",lead.view().id))
    assert(lead.act("send","Raid",lead.view().id))
    assert(not lead.act("send","Tells",lead.view().id))
    lead.sync.pulse()
    lead.sync.pulse()
    assert(#lead.out==1 and lead.view().queued==1)
    peer.receive("Liora","Raid",body(lead.out[1]))
    peer.sync.cancel()
    lead.zoning=true
    lead.sync.pulse()
    assert(lead.view().queued==0 and #lead.out==1)
    lead.zoning=false
    local lines=share(lead,"Raid")
    peer.receive("Liora","Raid",lines[2])
    assert(not peer.view().offer)
    peer.zoning=true
    assert(not deliver(peer,"Raid",lines))
    peer.zoning=false
    local o=assert(deliver(peer,"Raid",lines))
    peer.zoning=true
    assert(not peer.act("accept",o.ticket) and #peer.out==0)
    assert(lead.act("send","Raid",lead.view().id))
    lead.blocked="Raid"
    lead.sync.pulse()
    assert(lead.view().queued==0)
    assert(lead.act("send","Tells",lead.view().id) and lead.act("cancel"))
    assert(lead.view().queued==0 and lead.act("send","Group",lead.view().id))
    assert(lead.state.act("save",plan()) and lead.view().queued==0)
end)

test("failed chat requests stop delivery and never retry or report success automatically",function()
    local lead,peer=client("Liora",plan()),client("Mira")
    assert(not peer.act("send","Tells",peer.view().id))
    lead.muted=true
    assert(lead.act("send","Tells",lead.view().id))
    lead.sync.pulse()
    lead.muted=false
    lead.ms=lead.ms+10000
    lead.sync.pulse()
    assert(#lead.out==0 and lead.view().queued==0)
    local o=assert(deliver(peer,"Tells",share(lead,"Tells")))
    peer.muted=true
    assert(not peer.act("decline",o.ticket) and peer.view().offer and peer.saves==0)
    peer.muted=false
    assert(peer.act("accept",o.ticket))
    lead.receive("Mira","Tells",body(peer.out[1]))
    peer.muted=true
    assert(not peer.act("ready",o.ticket) and not peer.view().accepted.ready)
    peer.ms=peer.ms+10000
    peer.muted=false
    peer.sync.pulse()
    assert(#peer.out==1 and lead.row("Mira").status=="Accepted")
end)

test("an unassigned coordinator can distribute without taking a slot or replacing an open offer",function()
    local lead,peer=client("Liora",plan()),client("Mira")
    local c=plan()
    c.order,c.backup="Mira, Tamsin",""
    assert(lead.state.act("save",c))
    local o=assert(deliver(peer,"Raid",share(lead,"Raid")))
    assert(lead.view().recipients==2 and o.slot.role=="#1" and o.slot.next=="Tamsin")
    local second=client("Aldren",plan())
    for _,line in ipairs(share(second,"Raid")) do peer.receive("Aldren","Raid",line) end
    assert(peer.view().offer.ticket==o.ticket and peer.notices==1)
    peer.state.roster.liora=nil
    assert(not peer.act("accept",o.ticket) and #peer.out==0 and peer.saves==0)
end)

test("all presets reconstruct the displayed assignment, cadence, call and local token",function()
    for _,name in ipairs(engine.presets.names) do
        local c=plan(name)
        c.channel="Tell next"
        local lead,peer=client("Liora",c),client("Mira")
        local o=assert(deliver(peer,"Raid",share(lead,"Raid")),name)
        local r=lead.row("Mira")
        assert(o.config.preset==name and o.slot.role==r.role and o.slot.target==r.target)
        assert(o.slot.next==r.next and o.slot.offset==r.offset)
        assert(o.drafts[1].chat:find("/tell "..r.next.." ",1,true)==1)
        if name=="No downtime CCH" then assert(o.cycle==12.5 and r.offset==3.125 and o.warning)
        elseif name=="Paired CCH" then assert(r.role=="B1" and r.next=="Tamsin")
        elseif name=="Alternating tanks" then assert(r.target=="Vera" and o.drafts[1].effect:find("Vera"))
        elseif name=="Staggered CCH" then assert(r.offset==2.5 and o.config.gaps~="")
        elseif name=="Call relay" then assert(o.drafts[1].effect=="" and o.drafts[1].chat:find("Handoff for")) end
        assert(peer.act("accept",o.ticket) and peer.view().id==lead.view().id)
        assert(peer.state.draft("heal").token==o.drafts[1].token)
        peer.state.act("run")
        peer.ms=peer.ms+60000
        peer.state.tick()
        assert(#peer.out==1)
    end
end)

test("direct styles and silent channels generate only available actions",function()
    for _,style in ipairs({"Fast tank","Group heal","Spot heal","HoT","Cure"}) do
        local c=plan()
        c.style,c.channel=style,"Silent"
        local lead,peer=client("Liora",c),client("Mira")
        local o=assert(deliver(peer,"Group",share(lead,"Group")),style)
        assert(o.slot.role=="Direct" and #o.drafts==1 and o.drafts[1].chat=="")
        assert(peer.act("accept",o.ticket) and not peer.state.snapshot().chain)
    end
end)

test("a local gem override regenerates only the recipient's reviewed action and keeps the shared call",function()
    local lead,peer=client("Liora",plan()),client("Mira")
    peer.state.gems={"Greater Healing"}
    local o=assert(deliver(peer,"Raid",share(lead,"Raid")))
    local line=o.drafts[1].line
    assert(not peer.act("spell",o.ticket,"Other"))
    assert(peer.act("spell",o.ticket,"Greater Healing"))
    local d=peer.view().offer.drafts[1]
    assert(d.line~=line and d.effect:find("Greater Healing") and #peer.out==0 and peer.saves==0)
    assert(peer.act("accept",o.ticket,true) and peer.act("ready",o.ticket))
    assert(peer.state.snapshot().tag==lead.state.snapshot().tag)
    assert(peer.state.draft("heal").line==d.line)
    lead.receive("Mira","Tells",body(peer.out[2]))
    assert(lead.row("Mira").status=="Ready")
end)

test("long private distributions can reach the last healer before the queue expires",function()
    local c=plan("Staggered CCH")
    local people,gaps={},{}
    for i=1,52 do
        people[i]=string.char(65+math.floor((i-1)/26),65+(i-1)%26)
        gaps[i]="2.5"
    end
    c.order,c.gaps,c.backup=table.concat(people,","),table.concat(gaps,","),""
    local lead=client("Liora",c)
    local lines=share(lead,"Tells",people[52])
    assert(#lead.out>144 and #lines>=3)
end)

local title="Liora's Team_A - v1.2"
local function sendPreset(h,route,who)
    local start=#h.out
    local item=assert(h.act("previewPreset",title))
    assert(item.config.groups=="" and item.config.other=="" and not item.config.compact and not item.config.follow)
    local review={name=title,id=item.id,recipient=who}
    assert(h.act("sendPreset",route,review),h.view().message)
    local queued=h.view().queued
    assert(queued>0 and #h.out==start and h.view().route==route)
    local lines={}
    for i=1,queued do
        h.ms=h.ms+1500
        if h.view().channel then h.act("channel",route) else h.sync.pulse() end
        lines[i]=body(h.out[start+i])
        assert(lines[i]:match("^%[LL SY1%] T "))
    end
    assert(h.view().queued==0)
    return lines
end

test("saved presets are private copies for any named healer and never activate or reply",function()
    local lead,peer=client("Liora"),client("Outside",plan())
    local c=longPlan()
    c.channel,c.target="@Heal_Team","Willow"
    assert(lead.library.action("create",title,c).ok)
    local lines=sendPreset(lead,"Tells","Outside")
    assert(#lines>1 and not lead.view().id and not lead.view().version)
    for _,line in ipairs(lead.out) do assert(line:find("/tell Outside ",1,true)==1) end
    peer.state.act("run")
    local token=peer.state.snapshot().token
    peer.state.roster={}
    assert(not deliver(peer,"Tells",lines) and not peer.view().presetOffer)
    assert(peer.act("trust","Liora"))
    peer.receive("Liora","Tells",lines[2])
    assert(not peer.view().presetOffer)
    assert(not deliver(peer,"Tells",lines) and not peer.state.inbox)
    local item=assert(peer.view().presetOffer)
    assert(peer.state.presetInbox=="Liora" and item.name==title and item.sender=="Liora")
    assert(item.config.channel==c.channel and item.config.target=="Willow" and item.cycle==13.2)
    assert(not peer.act("accept",item.ticket) and not peer.act("decline",item.ticket))
    assert(not peer.act("importPreset","stale",title))
    peer.readOnly=true
    assert(not peer.act("importPreset",item.ticket,title) and peer.view().presetOffer)
    peer.readOnly=false
    assert(peer.library.action("create",title,plan()).ok)
    assert(not peer.act("importPreset",item.ticket,title:lower()))
    assert(peer.savedPresets[title].target=="Thorne")
    assert(peer.act("importPreset",item.ticket,"My copy"))
    local saved=peer.savedPresets["My copy"]
    assert(saved.target=="Willow" and saved.channel==c.channel and saved.order==c.order)
    assert(saved.groups=="" and saved.other=="" and not saved.follow and not saved.compact)
    assert(not peer.state.presetInbox and not peer.view().presetOffer)
    assert(not peer.act("importPreset",item.ticket,"Duplicate"))
    local snapshot=peer.state.snapshot()
    assert(snapshot.mode=="Running" and snapshot.token==token and snapshot.config.target=="Thorne")
    assert(#peer.out==0 and peer.saves==0)
end)

test("independent offers preserve hotkey readiness, including when presets have no assignments",function()
    local lead,peer=client("Liora",plan()),client("Mira")
    local hotkeys=assert(deliver(peer,"Group",share(lead,"Group")))
    local v=lead.view()
    local c=plan()
    c.style,c.channel,c.order="Spot heal","Silent",""
    assert(lead.library.action("create",title,c).ok)
    local lines=sendPreset(lead,"Raid")
    assert(lead.out[#lead.out]:match("^/rsay ") and deliver(peer,"Raid",lines).ticket==hotkeys.ticket)
    local item=assert(peer.view().presetOffer)
    assert(item.config.style=="Spot heal" and item.config.order=="" and not item.drafts)
    assert(v.version==lead.view().version and lead.row("Mira").status=="Pending")
    assert(not peer.act("importPreset",hotkeys.ticket,title))
    assert(peer.act("accept",hotkeys.ticket) and peer.view().presetOffer.ticket==item.ticket)
    assert(peer.act("ready",hotkeys.ticket))
    lead.receive("Mira","Tells",body(peer.out[#peer.out]))
    assert(lead.row("Mira").status=="Ready")
    deliver(peer,"Group",sendPreset(lead,"Group"))
    assert(lead.out[#lead.out]:match("^/gsay "))
    assert(not peer.act("dismissPreset",item.ticket) and not peer.act("importPreset",item.ticket,title))
    assert(peer.act("dismissPreset",peer.view().presetOffer.ticket))
    assert(not peer.view().presetOffer and peer.view().accepted.ready and peer.library.revision==0 and #peer.out==2)
end)

test("preset review rejects changed plans, invalid names, lost channels and expired offers",function()
    local lead,peer=client("Liora"),client("Mira")
    assert(lead.library.action("create",title,longPlan()).ok)
    local review={name=title,id=lead.act("previewPreset",title).id}
    for _,who in ipairs({"","Liora","liora","Mira /say bad",string.rep("a",33)}) do
        review.recipient=who
        assert(not lead.act("sendPreset","Tells",review))
    end
    review.recipient="Mira"
    assert(not lead.act("sendPreset","/1 Heals /say",review))
    lead.blocked="Group"
    assert(not lead.act("sendPreset","Group",review))
    assert(lead.library.action("update",title,plan("Paired CCH")).ok)
    assert(not lead.act("sendPreset","Tells",review) and #lead.out==0)
    review.id=lead.act("previewPreset",title).id
    assert(lead.act("sendPreset","/2 Heals",review) and not lead.act("sendPreset","Raid",review))
    lead.sync.pulse()
    assert(#lead.out==0)
    lead.act("channel","/2 Wrong")
    assert(lead.view().queued==0 and #lead.out==0)
    local lines=sendPreset(lead,"/2 Heals")
    assert(lead.out[#lead.out]:match("^/2 "))
    assert(not deliver(peer,"/8 Heals",lines))
    local item=assert(peer.view().presetOffer)
    assert(item.route=="/8 Heals" and item.config.preset=="Paired CCH")
    peer.ms=peer.ms+181000
    peer.sync.pulse()
    assert(not peer.state.presetInbox and not peer.act("importPreset",item.ticket,title))
    deliver(peer,"Raid",lines)
    assert(peer.act("trust","Aldren") and not peer.view().presetOffer)
    assert(peer.act("trust",""))
    deliver(peer,"Raid",lines)
    assert(peer.view().presetOffer)
    peer.state.roster.liora=nil
    assert(not peer.act("importPreset",item.ticket,title) and peer.act("dismissPreset",item.ticket))
    deliver(peer,"Group",lines)
    assert(peer.view().presetOffer)
    peer.sync.leave()
    assert(not peer.state.presetInbox and not peer.view().presetOffer and #peer.out==0)
end)

test("preset checksums, canonical fields, name bounds and envelope type are verified",function()
    local lead,peer=client("Liora"),client("Mira")
    assert(lead.library.action("create",title,plan()).ok)
    local line=sendPreset(lead,"Raid")[1]
    local payload=assert(line:match("1/1 (.+)$"))
    local fields=assert(payload:match("^[^|]+|(.+)$"))
    peer.receive("Liora","Raid",line:gsub("Thorne","Thorna"))
    peer.receive("Liora","Raid",line:gsub(" T "," P "))
    for _,bad in ipairs({"@Name","Name@","/cast","_","-",string.rep("X",33),"Title|bad",""}) do
        local data=bad.."|"..fields
        peer.receive("Liora","Raid",("[LL SY1] T Liora 1 %s 1/1 %s"):format(engine.tag(data),data))
    end
    for _,data in ipairs({fields,payload.."|keep",(payload:gsub("Thorne","99"))}) do
        peer.receive("Liora","Raid",("[LL SY1] T Liora 1 %s 1/1 %s"):format(engine.tag(data),data))
    end
    assert(not peer.view().presetOffer and not peer.view().offer and peer.notices==0)
    deliver(peer,"Raid",{line,line})
    assert(peer.notices==1 and peer.view().presetOffer)
end)

local function withUcs(me,c)
    local h=client(me,c)
    h.ucsAudience,h.ucsScope,h.frames="LocalRoom",me.."Scope",{}
    function h.ucsStatus() return h.offline and "offline" or "ready" end
    function h.sendUcs(frame)
        assert(#frame<=180 and not frame:find("LocalRoom") and not frame:find("Scope") and not frame:find("Private"))
        if h.offline then return false end
        h.frames[#h.frames+1]=frame
        return true
    end
    function h.flush(peer)
        local n=h.view().queued
        assert(n>0)
        for _=1,n do
            h.ms=h.ms+1300
            h.sync.pulse()
            peer.receive(me,engine.hidden,h.frames[#h.frames])
        end
        assert(#h.out==0 and #peer.out==0 and h.view().queued==0)
    end
    return h
end

test("split hotkeys require UCS, preserve the visible channel and always follow after acceptance",function()
    for _,channel in ipairs({"Raid","Group","@Heal_Team"}) do
        local c=plan()
        c.channel=channel
        local legacy=client("Liora",c)
        local data=share(legacy,"Raid")[1]:match("1/1 (.+)$")
        assert(select(2,data:gsub("|",""))==14)
        c.internal=true
        c.fmtIncoming="{marker} INC CH on %T {marker}"
        local lead,peer=withUcs("Liora",c),withUcs("Mira")
        local id=lead.view().id
        assert(id==engine.tag(data.."|UCS") and id~=legacy.view().id)
        for _,route in ipairs({"Raid","Group","Tells","/1 Heals"}) do
            assert(not lead.act("send",route,id) and lead.view().queued==0)
        end
        lead.offline=true
        assert(not lead.act("send",engine.hidden,id))
        lead.offline=false
        assert(lead.act("send",engine.hidden,id))
        lead.flush(peer)
        local o=assert(peer.view().offer)
        assert(o.config.internal and o.config.channel==channel and #peer.frames==0 and not peer.saved)
        peer.offline=true
        assert(not peer.act("accept",o.ticket) and not peer.saved and #peer.out==0)
        peer.offline=false
        assert(peer.act("accept",o.ticket,{follow=false}) and peer.saved.follow)
        assert(peer.saved.internal and peer.saved.channel==channel and peer.view().id==id)
        assert(peer.ucsAudience=="LocalRoom" and #peer.frames==1 and #peer.out==0)
        lead.receive("Mira","Tells",(peer.frames[1]:gsub("^SY1 ","[LL SY1] ")))
        assert(lead.row("Mira").status=="Pending")
        lead.receive("Mira",engine.hidden,peer.frames[1])
        assert(lead.row("Mira").status=="Accepted")
        assert(peer.act("ready",o.ticket) and #peer.frames==2 and #peer.out==0)
        lead.receive("Mira",engine.hidden,peer.frames[2])
        assert(lead.row("Mira").status=="Ready")
        local token=peer.state.snapshot().token
        peer.ucsScope="newRoom"
        peer.sync.ucsChanged()
        assert(peer.state.mode=="Stopped" and peer.state.snapshot().token~=token)
        assert(not peer.view().accepted and not peer.act("ready",o.ticket) and #peer.frames==2)
        lead.sync.ucsChanged()
        assert(lead.row("Mira").status=="Unsent")
    end
end)

test("ordinary hidden-only plans keep their 15 fields and their local follow choice",function()
    local c=plan()
    c.channel,c.internal=engine.hidden,false
    local lead,peer=withUcs("Liora",c),withUcs("Mira")
    assert(lead.act("send",engine.hidden,lead.view().id))
    lead.flush(peer)
    assert(select(2,lead.frames[1]:gsub("|",""))==14)
    local o=assert(peer.view().offer)
    assert(not o.config.internal and o.config.channel==engine.hidden)
    assert(peer.act("accept",o.ticket,false) and not peer.saved.follow and not peer.saved.internal)
end)

test("only the exact split marker is valid and visible copies cannot trigger a proposal",function()
    local peer=withUcs("Mira")
    local legacy=client("Liora",plan())
    local data=share(legacy,"Raid")[1]:match("1/1 (.+)$")
    for _,suffix in ipairs({"|ucs","|1","|","|UCS|","|UCS|UCS"}) do
        local payload=data..suffix
        peer.receive("Liora",engine.hidden,("SY1 P 1 %s 1/1 %s"):format(engine.tag(payload),payload))
    end
    local split=data.."|UCS"
    local packet=("[LL SY1] P Liora 2 %s 1/1 %s"):format(engine.tag(split),split)
    peer.receive("Liora","Raid",packet)
    assert(not peer.view().offer and not peer.view().presetOffer and peer.notices==0)
    peer.receive("Liora",engine.hidden,("SY1 P 2 %s 1/1 %s"):format(engine.tag(split),split))
    assert(peer.view().offer and peer.notices==1)
    peer.sync.ucsChanged()
    assert(not peer.view().offer and not peer.state.inbox and #peer.frames==0 and #peer.out==0)
end)

test("manual slots stay in order but get no offers and do not count toward team readiness",function()
    local c=plan()
    c.internal=true
    local lead,mira,tamsin=withUcs("Liora",c),withUcs("mira"),withUcs("Tamsin")
    local first=lead.view().id
    assert(lead.act("send",engine.hidden,first))
    lead.flush(mira)
    tamsin.receive("Liora",engine.hidden,lead.frames[1])
    local previous=mira.view().offer.ticket
    assert(mira.act("accept",previous) and tamsin.view().offer)
    c.manual="Mira, Tamsin"
    assert(lead.state.act("save",c))
    local v=lead.view()
    assert(v.id~=first and v.recipients==2 and #v.rows==5)
    assert(v.rows[1].next=="Mira" and v.rows[2].next=="Aldren" and v.rows[3].next=="Tamsin")
    assert(v.rows[2].manual and v.rows[2].status=="Manual" and v.rows[4].status=="Manual")
    assert(lead.act("send",engine.hidden,v.id))
    lead.flush(mira)
    local frame=lead.frames[#lead.frames]
    assert(frame:match("|UCS|Mira,Tamsin$"))
    tamsin.receive("Liora",engine.hidden,frame)
    assert(not mira.view().offer and not mira.view().accepted and not mira.act("ready",previous))
    assert(not tamsin.view().offer and mira.notices==1 and tamsin.notices==1)
    assert(#mira.frames==1 and #tamsin.frames==0 and mira.saves==1 and tamsin.saves==0)
    local ready=0
    function lead.state.alert(kind) if kind=="ready" then ready=ready+1 end end
    for _,who in ipairs({"Aldren","Brom"}) do
        local peer=withUcs(who)
        peer.receive("Liora",engine.hidden,frame)
        local o=assert(peer.view().offer)
        assert(o.config.manual==c.manual and o.config.order==c.order)
        assert(peer.act("accept",o.ticket) and peer.view().id==v.id)
        assert(peer.act("ready",o.ticket) and ready==0)
        lead.receive("Mira",engine.hidden,peer.frames[2])
        assert(ready==0 and lead.row("Mira").status=="Manual")
        lead.receive(who,engine.hidden,peer.frames[2])
        assert(lead.row(who).status=="Ready")
    end
    assert(ready==1 and #lead.out==0)
end)

test("paired manual first slots do not hide other lanes or change healer numbers",function()
    local c=plan("Paired CCH")
    c.internal,c.manual=true,"Liora, Mira"
    local lead,peer=withUcs("Aldren",c),withUcs("Tamsin")
    assert(lead.view().recipients==2 and lead.row("Liora").status=="Manual" and lead.row("Mira").status=="Manual")
    assert(lead.row("Aldren").role=="A2" and lead.row("Aldren").next=="Liora")
    assert(lead.act("send",engine.hidden,lead.view().id))
    lead.flush(peer)
    local o=assert(peer.view().offer)
    assert(o.slot.role=="B2" and o.slot.next=="Mira" and o.config.manual==c.manual)
    assert(peer.act("accept",o.ticket) and peer.view().id==lead.view().id)
end)

local socials={
    fmtHeal="LL_{slot} {healer} CH on {tank} - {next} next!",
    fmtSkip="LL {slot} Skip on {tank} - {next} next!",
    fmtReady="RL {slot} Ready on {tank}",
    fmtDecline="RL {slot} Not ready on {tank}",
    fmtIncoming="{marker} Casting on %T {marker}",
    fmtNext="{marker} {next} you're up!! {marker}"
}

test("custom socials survive a hotkey review without manual slots and never use visible chat",function()
    local c=plan()
    c.internal,c.channel=true,"@Heal_Team"
    for key,value in pairs(socials) do c[key]=value end
    local lead,peer=withUcs("Liora",c),withUcs("Mira")
    local id=lead.view().id
    for _,route in ipairs({"Raid","Group","Tells","/1 Heal_Team"}) do
        assert(not lead.act("send",route,id) and lead.view().queued==0)
    end
    assert(lead.act("send",engine.hidden,id))
    lead.flush(peer)
    local copy=client("Mira")
    for _,frame in ipairs(lead.frames) do
        copy.receive("Liora","Raid",(frame:gsub("^SY1 P ","[LL SY1] P Liora ")))
    end
    assert(not copy.view().offer and not copy.saved and copy.notices==0)
    local o=assert(peer.view().offer)
    assert(o.config.manual=="" and o.config.channel==c.channel and not peer.saved)
    for key,value in pairs(socials) do assert(o.config[key]==value,key) end
    assert(peer.act("accept",o.ticket) and peer.view().id==id and #peer.out==0)
    for key,value in pairs(socials) do assert(peer.saved[key]==value,key) end
    c.fmtNext=""
    assert(lead.state.act("save",c) and lead.view().id~=id and lead.view().updated)
    assert(not lead.act("send",engine.hidden,id))
end)

test("the social extension rejects noncanonical text, invalid commands and missing fields",function()
    local peer=withUcs("Mira")
    local base=share(client("Liora",plan()),"Raid")[1]:match("1/1 (.+)$")
    local ready="Ukwge3Nsb3R9IFJlYWR5IG9uIHt0YW5rfQ"
    local function offer(suffix)
        local data=base.."|UCS1||||"..suffix
        assert(#data<=144)
        peer.receive("Liora",engine.hidden,("SY1 P 1 %s 1/1 %s"):format(engine.tag(data),data))
        return peer.view().offer
    end
    for _,suffix in ipairs({"|||",ready.."||",ready.."||||",ready:sub(1,-2).."R|||",
        "A|||","A:|||","L2Nhc3QgMQ|||"}) do
        assert(not offer(suffix) and peer.notices==0)
    end
    local o=assert(offer(ready.."|||"))
    assert(o.config.fmtReady==socials.fmtReady and o.config.fmtSkip=="" and o.config.fmtNext=="")
end)

test("full-length socials and a large staggered roster fit UCS and reassemble before expiry",function()
    local c=plan("Staggered CCH")
    local order,gaps={"Liora","Mira"},{}
    for i=3,34 do order[i]="Aid"..string.char(65+i//26,65+i%26) end
    for i=1,#order do gaps[i]="59.125" end
    c.order,c.gaps=table.concat(order,", "),table.concat(gaps,",")
    c.internal,c.manual=true,table.concat(order,", ",3)
    c.channel,c.spell="@"..("A"):rep(64),("S"):rep(80)
    c.target,c.backup=("T"):rep(32),("B"):rep(32)
    for key,value in pairs(socials) do c[key]=value..("!"):rep(96-#value) end
    local lead,peer=withUcs("Liora"),withUcs("Mira")
    function lead.epoch() return 9999999999 end
    local label=("A"):rep(32)
    assert(lead.library.action("create",label,c).ok)
    local review=assert(lead.act("previewPreset",label))
    assert(not lead.act("sendPreset","Raid",review))
    assert(lead.act("sendPreset",engine.hidden,review))
    local count=lead.view().queued
    assert(count>10 and count<=14)
    for i=1,count do
        lead.ms,peer.ms=lead.ms+1300,peer.ms+1300
        lead.sync.pulse()
        peer.receive("Liora",engine.hidden,lead.frames[i])
        if i<count then assert(not peer.view().presetOffer) end
    end
    assert(#lead.frames[10]==176 and #lead.out==0 and #peer.out==0 and #peer.frames==0)
    local o=assert(peer.view().presetOffer)
    assert(peer.act("importPreset",o.ticket,label))
    local saved=makeLibrary(engine,peer).action("load",label).config
    assert(saved.manual==c.manual and saved.order==c.order and saved.channel==c.channel)
    for key in pairs(socials) do assert(saved[key]==c[key],key) end
end)

test("split preset copies use UCS, retain the selected chat route and expire on audience changes",function()
    local c=longPlan()
    c.channel,c.internal,c.manual="@Heal_Team",true,"Aldren, Tamsin"
    local lead,peer=withUcs("Liora"),withUcs("Mira")
    assert(lead.library.action("create",title,c).ok)
    local review=assert(lead.act("previewPreset",title))
    assert(review.config.internal and review.config.channel==c.channel)
    review.recipient="Mira"
    assert(not lead.act("sendPreset","Tells",review) and not lead.act("sendPreset","Raid",review))
    assert(lead.act("sendPreset",engine.hidden,review) and lead.view().queued>1)
    lead.flush(peer)
    local o=assert(peer.view().presetOffer)
    peer.ucsScope="Different"
    peer.sync.ucsChanged()
    assert(not peer.view().presetOffer and not peer.act("importPreset",o.ticket,title))
    assert(lead.act("sendPreset",engine.hidden,review))
    lead.flush(peer)
    local fresh=assert(peer.view().presetOffer)
    assert(fresh.ticket~=o.ticket and peer.act("importPreset",fresh.ticket,title))
    local saved=makeLibrary(engine,peer).action("load",title).config
    assert(saved.channel==c.channel and saved.internal and saved.follow and saved.manual==c.manual)
    assert(not peer.saved and not peer.state.snapshot().configured and #peer.frames==0 and #peer.out==0)
    assert(lead.act("sendPreset",engine.hidden,review))
    lead.sync.ucsChanged()
    assert(lead.view().queued==0)
end)

test("Modern preset sharing requires fresh confirmation and an explicit inbox save",function()
    local lead,peer=client("Liora"),client("Outside")
    assert(lead.library.action("create","A different plan",plan()).ok)
    assert(lead.library.action("create",title,plan("No downtime CCH")).ok)
    local function window(h)
        local click,inputs,shown=nil,{},{}
        local function noop() end
        local ui={SameLine=noop, TextWrapped=noop, Separator=noop, SetNextItemWidth=noop, IsItemHovered=noop,
            BeginChild=function() return true end, EndChild=noop,
            InputText=function(id,current) return inputs[id] or current end}
        local factory=assert(loadfile("lifeline/ui/modern/lib/sharing.lua","t",
            setmetatable({ui=ui},{__index=_G})))()
        local render=factory({
            at=noop,text=noop,fit=function(value) return value end,combo=function(id,current) return inputs[id] or current end,
            button=function(label,_,_,disabled)
                if disabled then return end
                shown[label]=true
                if click==label then click=nil return true end
            end
        })
        local p={sync=h.act,library=h.library.action}
        local function draw(label,requested)
            local s=h.state.snapshot()
            s.libraryRevision=h.library.revision
            click,shown=label,{}
            render(p,s,{},1,requested,requested and title)
            assert(not click,"Missing control "..tostring(click))
            return shown
        end
        return draw,inputs
    end
    local send,input=window(lead)
    assert(not send(nil,"Presets")["Review share"])
    input["##presetRecipient"]="Outside"
    send("Review share")
    assert(lead.library.action("update",title,plan("Alternating tanks")).ok)
    assert(not send()["Confirm send"])
    send("Review share")
    input["##presetRecipient"]="Other"
    assert(not send()["Confirm send"])
    input["##presetRecipient"]="Outside"
    send("Review share")
    send("Cancel")
    assert(lead.view().queued==0)
    send("Review share")
    send("Confirm send")
    assert(lead.view().queued>0 and #lead.out==0)
    for _=1,lead.view().queued do
        lead.ms=lead.ms+1500
        lead.sync.pulse()
        local line=lead.out[#lead.out]
        assert(line:match("^/tell Outside "))
        peer.receive("Liora","Tells",body(line))
    end
    local receive,fields=window(peer)
    local controls=receive()
    assert(controls["Save copy"] and controls.Dismiss and not controls["Accept plan"])
    assert(not peer.savedPresets and not peer.view().offer)
    fields["##presetCopy"]="Raid copy"
    receive("Save copy")
    assert(peer.savedPresets["Raid copy"].preset=="Alternating tanks" and not peer.view().presetOffer)
    assert(#peer.out==0 and not peer.state.snapshot().configured)
end)

print(count.." sync checks passed")
