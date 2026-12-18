-- Run from the add-on root with lua tests/engine_test.lua. No client, network or real clock.
local Engine = dofile("lifeline/engine.lua")
Engine.presets = dofile("lifeline/presets.lua")
local start=dofile("tests/start_chain.lua")
local count = 0
local function test(title, check)
    local ok, err = pcall(check)
    assert(ok, title .. " / " .. tostring(err))
    count = count + 1
    print("ok", title)
end

local function plan(overrides)
    local c = Engine.defaults("Liora")
    c.target, c.order, c.backup = "Thorne", "Liora, Aldren, Mira", "Brom"
    for key, value in pairs(overrides or {}) do c[key] = value end
    return c
end

local function fixture(me, config)
    local h = {me=me, ms=1000, sent={}, casts={}, online=true, writable=true, ready=true}
    function h.now() return h.ms end
    function h.present() return h.online end
    function h.save(c) h.saved = c return h.writable end
    function h.canSend() return not h.channelMissing end
    function h.send(line)
        if h.muted then return false end
        h.sent[#h.sent+1] = line
        return true
    end
    function h.cast(spell, aim, tank)
        h.casts[#h.casts+1] = {spell=spell, aim=aim, tank=tank}
        return h.ready, "Gem unavailable"
    end
    local e = Engine.new(h, config)
    function h.advance(ms)
        h.ms = h.ms + ms
        e.tick()
        return e.snapshot()
    end
    return e, h
end

test("invalid plans cannot become executable", function()
    for _, change in ipairs({
        {order="Liora"}, {order="Liora, liora"}, {backup="aldren"}, {target="Thorne /say"},
        {spell="Heal\n/cast 2"}, {spell="${Me.Name}"}, {interval=0}, {interval=61},
        {style="Unknown"}, {channel="Unknown"}, {style="Call relay",channel="Silent"},
        {style="Spot heal",channel="Tell next"},
        {style="Staggered CCH",gaps="2,3"}, {style="Staggered CCH",gaps="2,3,0"}
    }) do assert(not Engine.parse(plan(change))) end
    local e, h = fixture("Liora")
    e.act("run")
    e.act("heal")
    assert(not e.draft("heal") and not e.snapshot().configured)
    assert(not e.act("save", plan({target=""})))
    assert(not h.saved and #h.casts == 0 and #h.sent == 0)
end)

test("saved order, host save failure and stale social protection", function()
    local e, h = fixture("Liora", plan())
    local old = e.draft("heal")
    assert(old.line == "/lifeline heal " .. old.token and #old.label <= 15)
    local update = plan({order=" Liora   Mira,Aldren ",interval="2.45",channel="Tell next"})
    h.writable = false
    assert(not e.act("save", update) and e.snapshot().next == "Aldren")
    h.writable = true
    assert(e.act("save", update) and h.saved.order == "Liora, Mira, Aldren")
    assert(e.snapshot().next == "Mira" and e.snapshot().left == 2500)
    e.act("heal", old.token)
    assert(#h.casts == 0 and #h.sent == 0)
    local fresh = e.draft("heal")
    e.act("heal", fresh.token)
    assert(#h.casts == 1 and h.sent[1]:match("^/tell Mira ") and h.sent[1]:find("2.5s",1,true))
    assert(e.snapshot().active == "Mira")
    e.act("heal", fresh.token)
    assert(#h.casts == 1 and #h.sent == 1)
    e.act("jump", 1)
    assert(e.act("save", plan({spell="Greater Healing"})))
    e.act("heal", old.token)
    assert(#h.casts == 1)
end)

test("deadline holds indefinitely, only a manual late press casts", function()
    for _, style in ipairs({"Timed CCH","Staggered CCH"}) do
        local e, h = fixture("Liora", plan({style=style}))
        e.act("compact")
        assert(e.snapshot().compact)
        start(Engine,{e,h.sent})
        local remaining = h.advance(500).left
        assert(remaining > 0)
        e.act("run")
        assert(h.advance(60000).left == remaining)
        e.act("run")
        assert(h.advance(remaining-1).mode == "Running")
        assert(h.advance(1).mode == "Missed")
        e.act("run")
        local late = h.advance(60000)
        assert(late.mode == "Missed" and late.active == "Liora" and late.left == 0)
        assert(#h.casts == 0 and #h.sent == 0)
        e.act("heal", late.token)
        assert(e.snapshot().active == "Aldren" and e.snapshot().mode == "Running")
        assert(#h.casts == 1 and h.casts[1].tank == "Thorne" and h.casts[1].aim == "tank")
        e.act("stop")
        assert(h.advance(30000).active == "Liora" and #h.casts == 1)
    end
end)

test("staggered offsets and handoffs follow each individual gap, including wrap", function()
    local cfg = plan({style="Staggered CCH",gaps="2, 4.5, 1"})
    local e, h = fixture("Liora", cfg)
    local s = e.snapshot()
    assert(s.offsets[1] == 0 and s.offsets[2] == 2 and s.offsets[3] == 6.5 and s.cycle == 7.5)
    start(Engine,{e,h.sent})
    e.act("heal", s.token)
    assert(e.snapshot().left == 2000 and h.sent[1]:find("in 2.0s",1,true))
    e.act("mark")
    assert(e.snapshot().left == 4500)
    e.act("mark")
    assert(e.snapshot().left == 1000 and e.snapshot().active == "Liora")
    cfg.gaps = "2, 4.5, 1.5"
    assert(e.act("save", cfg))
    e.act("heal", s.token)
    assert(#h.casts == 1)
end)

test("downtime, emergency, skip and local re-sync never cast", function()
    local e, h = fixture("Liora", plan())
    start(Engine,{e,h.sent})
    e.act("status", "Liora", "OOM")
    assert(table.remove(h.sent):find("/rsay Availability OOM",1,true)==1)
    assert(e.snapshot().mode == "Paused" and e.snapshot().blocked)
    e.act("heal", e.snapshot().token)
    assert(#h.sent == 0)
    e.act("sos", e.draft("sos").token)
    assert(h.sent[1]:find("Extra heals needed") and e.snapshot().active == "Liora")
    e.act("skip", e.draft("skip").token)
    assert(h.sent[2]:match("^/rsay Skipping Thorne %- Aldren next in 3%.0s %[%x+%-0%]$") and e.snapshot().active=="Aldren")
    assert(e.mode=="Running")
    e.act("mark")
    assert(e.snapshot().active == "Mira")
    e.act("mark")
    assert(e.snapshot().mode == "Paused" and e.snapshot().blocked)
    e.act("jump", 2)
    assert(e.snapshot().active == "Aldren" and #h.sent == 2 and #h.casts == 0)
end)

test("a ready backup covers exactly one turn", function()
    local e, h = fixture("Brom", plan())
    local lead,a=fixture("Liora",plan())
    start(Engine,{lead,a.sent},{e,h.sent})
    assert(h.advance(4000).mode=="Standby")
    e.act("status", "Brom", "Offline")
    e.act("cover")
    assert(not e.snapshot().covering)
    e.act("status", "Brom", "Ready")
    e.act("cover")
    assert(#h.sent==2 and not e.snapshot().pendingCover)
    lead.act("cover")
    e.receive("Liora","Raid",a.sent[1]:sub(7))
    assert(e.snapshot().pendingCover.mine and not e.snapshot().turn)
    e.act("acceptCover",e.snapshot().pendingCover.id)
    local s = e.snapshot()
    assert(s.active == "Brom" and s.scheduled == "Liora" and s.next == "Aldren")
    assert(#h.casts==0 and #h.sent==3 and a.sent[1]:find("Cover request - Brom, heal Thorne for Liora",1,true))
    e.act("heal", s.token)
    assert(#h.casts == 1 and h.sent[4]:find("Aldren next"))
    assert(not e.snapshot().covering and e.snapshot().active == "Aldren" and e.mode=="Standby")
end)

test("direct styles pass the intended aim to a single manual cast", function()
    for style, aim in pairs({["Fast tank"]="tank",["Group heal"]="group",["Spot heal"]="current",
                             HoT="current",Cure="current"}) do
        local e, h = fixture("Liora", plan({style=style,spell="Greater Healing",channel="Silent"}))
        e.act("run")
        assert(h.advance(50000).mode == "Stopped" and #h.casts == 0)
        assert(not e.draft("skip") and not e.draft("sos"))
        e.act("heal", e.draft("heal").token)
        assert(#h.casts == 1 and h.casts[1].aim == aim and h.casts[1].spell == "Greater Healing")
        assert(#h.sent == 0)
    end
end)

test("zoning and a refused spell never announce or pass the turn", function()
    local e, h = fixture("Liora", plan())
    start(Engine,{e,h.sent})
    local token = e.snapshot().token
    h.online = false
    e.act("heal", token)
    assert(#h.casts == 0)
    h.online, h.channelMissing = true, true
    e.act("heal", token)
    assert(#h.casts == 0 and #h.sent == 0)
    h.channelMissing, h.ready = false, false
    e.act("heal", token)
    assert(#h.casts == 1 and #h.sent == 0 and e.snapshot().active == "Liora")
    assert(e.snapshot().message == "Gem unavailable")
    h.ready, h.muted = true, true
    e.act("heal", token)
    assert(#h.casts == 2 and #h.sent == 0 and e.snapshot().active == "Aldren")
    h.muted=false
    e.act("resend",e.snapshot().resendId)
    assert(#h.sent==1 and h.sent[1]:find("Aldren next"))
    h.advance(60000)
    assert(#h.casts == 2)
end)

test("one group press sends one readable handoff, and repeated delivery advances once", function()
    local c=plan({order="Liora, Aldren",channel="Group",follow=true})
    local lead,out=fixture("Liora",c)
    local peer,seen=fixture("Aldren",c)
    start(Engine,{lead,out.sent},{peer,seen.sent})
    assert(seen.advance(60000).mode=="Ready" and #out.sent==0)
    local d=lead.draft("heal")
    assert(d.chat:match("^/gsay Healing Thorne %- Aldren next in 3%.0s %[%x+%-0%]$"))
    lead.act("heal",d.token)
    lead.act("heal",d.token)
    assert(#out.casts==1 and #out.sent==1 and out.sent[1]==d.chat)
    local body=d.chat:sub(7)
    peer.receive("Liora","Group",body)
    seen.advance(200)
    peer.receive("Liora","Group",body)
    assert(peer.snapshot().turn and peer.snapshot().left==2800)
    assert(#seen.sent==0 and #seen.casts==0)
end)

test("legacy tags must match the plan and sender, clean calls must match the whole handoff",function()
    local c=plan({follow=true,channel="Tell next"})
    local peer,h=fixture("Aldren",c)
    local tag=peer.snapshot().tag
    local legacy="[LL "..tag.."] Liora Healing on Thorne - Aldren next in 3.0s"
    assert(peer.mode=="Ready")
    for _,bad in ipairs({
        legacy:gsub(tag,"00000000"),legacy:gsub("Liora","Mira"),
        "Healing Thorne - Aldren next in 2.0s","Healing Thorne - Mira next in 3.0s",
        "Healing Other - Aldren next in 3.0s","Healing Thorne - Aldren next in 3.0s extra"
    }) do
        peer.receive("Liora","Tell next",bad)
        assert(not peer.snapshot().turn)
    end
    peer.receive("Liora","Tell next",legacy)
    h.advance(250)
    peer.receive("Liora","Tell next","Healing Thorne - Aldren next in 3.0s")
    assert(peer.snapshot().turn and peer.snapshot().left==2750 and #h.casts==0 and #h.sent==0)
end)

test("matching advisory chat advances the display once without commands", function()
    local sender,out = fixture("Liora", plan())
    local body = sender.draft("heal").chat:match("^/rsay (.+)$")
    local e, h = fixture("Aldren", plan({follow=true}))
    e.act("stop")
    e.receive("Liora","Raid",body)
    e.act("run")
    start(Engine,{sender,out.sent},{e,h.sent})
    e.receive("Liora","Raid",body)
    assert(e.snapshot().active=="Liora")
    body=sender.draft("heal").chat:sub(7)
    e.receive("Mira","Raid",body)
    e.receive("Liora","Group",body)
    e.receive("Liora","Raid",body .. " extra")
    assert(e.snapshot().active == "Liora")
    e.receive("Liora","Raid",body)
    e.receive("Liora","Raid",body)
    assert(e.snapshot().active == "Aldren")
    assert(h.advance(30000).mode == "Missed" and #h.casts == 0 and #h.sent == 0)
    local disabled = fixture("Aldren", plan({follow=false}))
    disabled.act("run")
    disabled.receive("Liora","Raid",body)
    assert(disabled.snapshot().active == "Liora")
end)

test("private tells cue only the named successor despite missing intervening calls", function()
    local cfg = plan({style="Staggered CCH", gaps="2,4,1", channel="Tell next", follow=true})
    local e,h = fixture("Mira", cfg)
    local sender = fixture("Aldren",cfg)
    local wrong = fixture("Liora",cfg)
    local body = sender.draft("heal").chat:match("^/tell Mira (.+)$")
    assert(e.mode=="Ready")
    e.receive("Liora","Tell next",wrong.draft("heal").chat:match("^/tell Aldren (.+)$"))
    e.receive("Liora","Tell next",body)
    assert(e.snapshot().active == "Liora")
    e.receive("Aldren","Tell next",body)
    assert(e.snapshot().active == "Mira" and e.snapshot().left == 4000)
    h.advance(200)
    e.receive("Aldren","Tell next",body)
    assert(e.snapshot().left == 3800 and #h.casts == 0 and #h.sent == 0)
end)

test("a backup's handoff needs a matching cover request for the current slot", function()
    local sender,out = fixture("Brom", plan())
    local e, h = fixture("Aldren", plan({follow=true}))
    local lead,a=fixture("Liora",plan())
    start(Engine,{lead,a.sent},{sender,out.sent},{e,h.sent})
    lead.act("cover")
    sender.receive("Liora","Raid",a.sent[1]:sub(7))
    sender.act("acceptCover",sender.snapshot().pendingCover.id)
    local body = sender.draft("skip").chat:match("^/rsay (.+)$")
    e.receive("Brom","Raid",body)
    assert(e.snapshot().active == "Liora")
    e.receive("Liora","Raid",a.sent[1]:sub(7))
    e.receive("Brom","Raid",body)
    assert(e.snapshot().active=="Liora")
    e.receive("Brom","Raid",out.sent[1]:match("^/rsay (.+)$"))
    assert(e.snapshot().active=="Brom")
    e.receive("Brom","Raid",body)
    assert(e.snapshot().active == "Aldren" and not e.snapshot().covering)
    assert(#h.casts == 0 and #h.sent == 0)
end)

test("relay only calls and pauses for an unavailable next healer", function()
    local c=plan({style="Call relay",channel="Group"})
    local e,h=fixture("Liora",c)
    local peer,b=fixture("Aldren",c)
    start(Engine,{e,h.sent},{peer,b.sent})
    assert(h.advance(60000).mode == "Listening" and #h.sent == 0)
    peer.act("status","Aldren","Break")
    e.receive("Aldren","Group",b.sent[1]:sub(7))
    e.act("heal", e.draft("heal").token)
    assert(#h.casts==0 and #h.sent==1 and h.sent[1]:match("^/gsay Handoff for Thorne %- Aldren next %[%x+%-0%]$"))
    assert(e.snapshot().active == "Aldren" and e.snapshot().mode == "Paused")
end)

test("ready checks require the same lane, plan and channel, and allow a local spell",function()
    local lead,out=fixture("Liora",plan())
    lead.act("run")
    local body=assert(out.sent[1]:match("^/rsay (.+)$"))
    for _,change in ipairs({{style="Call relay"},{interval=4},{order="Liora, Mira, Aldren"},
        {target="Other"},{channel="Group"},{follow=false},{backup="Cora"}}) do
        local peer,h=fixture("Aldren",plan(change))
        peer.receive("Liora","Raid",body)
        assert(not peer.snapshot().check and #h.sent==0 and #h.casts==0)
        if not change.channel and change.follow~=false then
            assert(peer.snapshot().message:find("Plan mismatch"))
        end
    end
    local backup,h=fixture("Brom",plan({spell="Nature's Touch"}))
    backup.act("run") -- pause standby
    backup.receive("Liora","Raid",body)
    assert(not backup.snapshot().check)
    backup.act("run")
    backup.receive("Liora","Raid",body)
    local id=backup.snapshot().check.id
    assert(#h.sent==0 and #h.casts==0)
    backup.act("reply",id,"Ready")
    local vote=assert(h.sent[1]:match("^/tell Liora (.+)$"))
    lead.receive("Brom","Raid",vote)
    assert(lead.snapshot().check.count==1)
    lead.receive("Brom","Tell next",vote)
    assert(lead.snapshot().check.count==2 and not lead.snapshot().check.complete)
    assert(lead.applyLive("Thorne","",2500))
    lead.receive("Brom","Tell next",vote)
    assert(not lead.snapshot().check and lead.snapshot().needsCheck)
end)

test("the hidden room envelope must agree with the check inside it",function()
    local c=plan({channel=Engine.hidden})
    local lead,a=fixture("Liora",c)
    local peer,h=fixture("Aldren",c)
    function a.sendUcs(line) a.sent[1]=line return true end
    lead.act("run")
    local frame=a.sent[1]
    local bad=frame:gsub("^C1 %x+ ","C1 00000000 ")
    assert(bad~=frame)
    peer.receive("Liora",Engine.hidden,bad)
    assert(not peer.snapshot().check and peer.snapshot().message:find("Plan mismatch"))
    peer.receive("Liora",Engine.hidden,frame)
    assert(peer.snapshot().check and #h.sent==0)
end)

test("only the assigned lane waits for a paired backup",function()
    local c=plan({order="Liora, Aldren, Mira, Cora",preset="Paired CCH",lane=2})
    local first,a=fixture("Liora",c)
    local second,b=fixture("Aldren",c)
    local backup,h=fixture("Brom",c)
    first.act("run")
    assert(first.snapshot().check.total==2 and not first.snapshot().sharedCover)
    backup.receive("Liora","Raid",a.sent[1]:sub(7))
    assert(not backup.snapshot().check)
    second.act("run")
    assert(second.snapshot().check.total==3)
    backup.receive("Aldren","Raid",b.sent[1]:sub(7))
    assert(backup.snapshot().check.opener=="Aldren" and #h.sent==0)
    first.act("reset")
    start(Engine,{first,a.sent})
    first.act("cover")
    assert(not first.snapshot().covering and not first.snapshot().pendingCover and #a.sent==1)
end)

test("a timed out slot can be covered once, then a new pull needs a new check",function()
    local c=plan({order="Liora, Aldren"})
    local lead,a=fixture("Liora",c)
    local nextHealer,b=fixture("Aldren",c)
    local backup,h=fixture("Brom",c)
    local function launch()
        start(Engine,{lead,a.sent},{nextHealer,b.sent},{backup,h.sent})
    end
    launch()
    assert(a.advance(5000).mode=="Missed" and h.advance(5000).mode=="Standby")
    lead.act("cover","Aldren","Thorne")
    lead.act("cover","Liora","Other")
    assert(not lead.snapshot().covering and #a.sent==0)
    a.muted=true
    lead.act("cover")
    assert(not lead.snapshot().covering and #a.sent==0)
    a.muted=false
    lead.act("cover")
    local request=a.sent[1]:sub(7)
    local notices={}
    function h.notify(message) notices[#notices+1]=message end
    backup.act("close")
    backup.receive("Liora","Raid",request)
    backup.receive("Liora","Raid",request)
    assert(#notices==1 and notices[1]:find("asked Brom to cover Liora on Thorne",1,true))
    backup.act("full")
    nextHealer.receive("Liora","Raid",request)
    assert(not backup.snapshot().turn and lead.mode=="Missed")
    backup.act("acceptCover",backup.snapshot().pendingCover.id)
    local accepted=table.remove(h.sent):sub(7)
    lead.receive("Brom","Raid",accepted)
    nextHealer.receive("Brom","Raid",accepted)
    assert(backup.snapshot().turn and lead.mode=="Running" and lead.left==3000)
    backup.act("skip",backup.snapshot().token)
    lead.receive("Brom","Raid",h.sent[1]:sub(7))
    nextHealer.receive("Brom","Raid",h.sent[1]:sub(7))
    nextHealer.act("heal",nextHealer.snapshot().token)
    backup.receive("Aldren","Raid",b.sent[1]:sub(7))
    lead.receive("Aldren","Raid",b.sent[1]:sub(7))
    backup.receive("Liora","Raid",request)
    assert(backup.mode=="Standby" and backup.snapshot().active=="Liora")
    lead.act("reset")
    launch()
    backup.receive("Liora","Raid",request)
    assert(not backup.snapshot().covering and #h.casts==0)
end)

test("relay cover hands off with no timers or spell requests",function()
    local c=plan({style="Call relay",order="Liora, Aldren"})
    local lead,a=fixture("Liora",c)
    local backup,h=fixture("Brom",c)
    start(Engine,{lead,a.sent},{backup,h.sent})
    lead.act("cover")
    backup.receive("Liora","Raid",a.sent[1]:sub(7))
    backup.act("acceptCover",backup.snapshot().pendingCover.id)
    lead.receive("Brom","Raid",table.remove(h.sent):sub(7))
    assert(h.advance(60000).mode=="Listening" and backup.snapshot().turn)
    backup.act("heal",backup.snapshot().token)
    assert(h.sent[1]:match("^/rsay Handoff for Thorne %- Aldren next %[%x+%-0%]$") and #h.casts==0)
    lead.receive("Brom","Raid",h.sent[1]:sub(7))
    assert(lead.snapshot().active=="Aldren" and backup.mode=="Standby")
end)

test("a lost start still permits verified cover for the opener, never a failed withdrawal",function()
    local c=plan({order="Liora, Aldren"})
    local lead,a=fixture("Liora",c)
    local nextHealer,b=fixture("Aldren",c)
    local backup,h=fixture("Brom",c)
    lead.act("run")
    local id=lead.snapshot().check.id
    for _,pair in ipairs({{nextHealer,b},{backup,h}}) do
        local e,out=pair[1],pair[2]
        e.receive("Liora","Raid",a.sent[1]:sub(7))
        e.act("reply",id,"Ready")
        lead.receive(e.me,"Tell next",out.sent[1]:match("^/tell Liora (.+)$"))
    end
    b.muted=true
    nextHealer.act("reply",id,"Not ready")
    assert(not nextHealer.snapshot().check.response and nextHealer.message:find("Tell Liora"))
    lead.act("begin",id)
    nextHealer.receive("Liora","Raid",a.sent[2]:sub(7))
    lead.act("cover")
    local request=a.sent[3]:sub(7)
    nextHealer.receive("Liora","Raid",request)
    assert(nextHealer.snapshot().needsCheck and not nextHealer.snapshot().pendingCover)
    backup.receive("Aldren","Raid",request)
    backup.receive("Liora","Raid",request:gsub("Thorne","Other"))
    assert(backup.snapshot().needsCheck)
    backup.receive("Liora","Raid",request)
    local s=backup.snapshot()
    assert(not s.needsCheck and s.pendingCover.mine and s.active=="Liora")
    backup.act("run")
    backup.act("acceptCover",s.pendingCover.id)
    assert(backup.mode=="Paused" and not backup.snapshot().covering and #h.sent==1)
end)

test("manual plans keep local timing and local cover",function()
    for _,change in ipairs({{follow=false},{channel="Silent"},{channel="Tell next"}}) do
        local backup,h=fixture("Brom",plan(change))
        backup.act("run")
        assert(backup.mode=="Running" and not backup.snapshot().needsCheck and not backup.snapshot().sharedCover)
        backup.act("cover")
        assert(backup.snapshot().turn and #h.sent==0 and #h.casts==0)
    end
end)

print(count .. " engine checks passed")
