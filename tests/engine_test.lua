-- Run from the add-on root with lua tests/engine_test.lua. No client, network or real clock.
local Engine = dofile("lifeline/engine.lua")
Engine.presets = dofile("lifeline/presets.lua")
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
        e.act("run")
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
    e.act("run")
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
    e.act("run")
    e.act("status", "Liora", "OOM")
    assert(e.snapshot().mode == "Paused" and e.snapshot().blocked)
    e.act("heal", e.snapshot().token)
    assert(#h.sent == 0)
    e.act("sos", e.draft("sos").token)
    assert(h.sent[1]:find("Extra heals needed") and e.snapshot().active == "Liora")
    e.act("skip", e.draft("skip").token)
    assert(h.sent[2]=="/rsay Skipping Thorne - Aldren next in 3.0s" and e.snapshot().active == "Aldren")
    e.act("run")
    e.act("mark")
    assert(e.snapshot().active == "Mira")
    e.act("mark")
    assert(e.snapshot().mode == "Paused" and e.snapshot().blocked)
    e.act("jump", 2)
    assert(e.snapshot().active == "Aldren" and #h.sent == 2 and #h.casts == 0)
end)

test("a ready backup covers exactly one turn", function()
    local e, h = fixture("Brom", plan())
    e.act("run")
    h.advance(4000)
    e.act("status", "Brom", "Offline")
    e.act("cover")
    assert(not e.snapshot().covering)
    e.act("status", "Brom", "Ready")
    e.act("cover")
    local s = e.snapshot()
    assert(s.active == "Brom" and s.scheduled == "Liora" and s.next == "Aldren")
    assert(#h.casts == 0)
    e.act("heal", s.token)
    assert(#h.casts == 1 and h.sent[1]:find("Aldren next"))
    assert(not e.snapshot().covering and e.snapshot().active == "Aldren")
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
    assert(#h.casts == 2 and #h.sent == 0 and e.snapshot().active == "Liora")
    h.advance(60000)
    assert(#h.casts == 2)
end)

test("one group press sends one readable handoff, and repeated delivery advances once", function()
    local c=plan({order="Liora, Aldren",channel="Group",follow=true})
    local lead,out=fixture("Liora",c)
    local peer,seen=fixture("Aldren",c)
    lead.act("run")
    peer.act("run")
    local d=lead.draft("heal")
    assert(d.chat=="/gsay Healing Thorne - Aldren next in 3.0s")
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
    peer.act("run")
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
    local sender = fixture("Liora", plan())
    local body = sender.draft("heal").chat:match("^/rsay (.+)$")
    local e, h = fixture("Aldren", plan({follow=true}))
    e.receive("Liora","Raid",body)
    e.act("run")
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
    e.act("run")
    e.receive("Liora","Tell next",wrong.draft("heal").chat:match("^/tell Aldren (.+)$"))
    e.receive("Liora","Tell next",body)
    assert(e.snapshot().active == "Liora")
    e.receive("Aldren","Tell next",body)
    assert(e.snapshot().active == "Mira" and e.snapshot().left == 4000)
    h.advance(200)
    e.receive("Aldren","Tell next",body)
    assert(e.snapshot().left == 3800 and #h.casts == 0 and #h.sent == 0)
end)

test("incoming backup calls need explicit coverage", function()
    local sender = fixture("Brom", plan())
    sender.act("cover")
    local body = sender.draft("skip").chat:match("^/rsay (.+)$")
    local e, h = fixture("Aldren", plan({follow=true}))
    e.act("run")
    e.receive("Brom","Raid",body)
    assert(e.snapshot().active == "Liora")
    e.act("cover")
    e.receive("Brom","Raid",body)
    assert(e.snapshot().active == "Aldren" and not e.snapshot().covering)
    assert(#h.casts == 0 and #h.sent == 0)
end)

test("relay only calls and pauses for an unavailable next healer", function()
    local e, h = fixture("Liora", plan({style="Call relay",channel="Group"}))
    e.act("run")
    assert(h.advance(60000).mode == "Listening" and #h.sent == 0)
    e.act("status","Aldren","Break")
    e.act("heal", e.draft("heal").token)
    assert(#h.casts == 0 and #h.sent == 1 and h.sent[1]=="/gsay Handoff for Thorne - Aldren next")
    assert(e.snapshot().active == "Aldren" and e.snapshot().mode == "Paused")
end)

print(count .. " engine checks passed")
