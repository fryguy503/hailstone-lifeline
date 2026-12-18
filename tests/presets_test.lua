-- Synthetic rotations and a manual clock. Run from the add-on root.
local P = dofile("lifeline/presets.lua")
local E = dofile("lifeline/engine.lua")
local start=dofile("tests/start_chain.lua")
E.presets = P
local count = 0
local function test(title, check)
    local ok, err = pcall(check)
    assert(ok, title.." / "..tostring(err))
    count = count + 1
    print("ok", title)
end

local function draft(name, overrides)
    local c = E.defaults("Mira")
    c.order, c.target, c.backup = "Liora, Aldren, Mira, Caelis, Nysera", "Thorne", "Brom"
    c = assert(P.apply(c,name))
    for key,value in pairs(overrides or {}) do c[key] = value end
    return c
end

local function fixture(me, c)
    local host = {me=me, time=0, casts={}, calls={}}
    function host.now() return host.time end
    function host.present() return true end
    function host.cast(spell, aim, target)
        assert(spell == "Complete Heal" and aim == "tank")
        host.casts[#host.casts+1] = target
        return true
    end
    function host.send(body) host.calls[#host.calls+1] = body return true end
    return E.new(host,c), host
end

test("all templates create editable drafts without touching the active plan", function()
    local source = draft("Even CCH",{spell="Remedy",interval=4,channel="Silent",other="Cures"})
    assert(#P.names == 6)
    for _,name in ipairs(P.names) do
        local edited = assert(P.apply(source,name))
        assert(edited ~= source and edited.preset == name)
        assert(edited.order == source.order and edited.other == "Cures" and edited.backup == "Brom")
        if name == "Call relay" then assert(edited.channel ~= "Silent")
        else assert(edited.spell == "Complete Heal") end
    end
    assert(source.spell == "Remedy" and source.interval == 4 and source.channel == "Silent")
    assert(not P.apply(source,"Unknown"))
    assert(not E.parse(draft("Even CCH",{preset="Unknown"})))
end)

test("legacy styles and direct healing do not inherit a hidden lane or second target", function()
    local c = draft("Paired CCH",{second="Wren",lane=2})
    c.style = "Fast tank"
    local p = assert(E.parse(c))
    assert(p.c.preset == "" and not p.chain and not p.lane and p.c.second == "")
    c.preset,c.style,c.interval = nil,"Timed CCH",3
    p = assert(E.parse(c))
    assert(p.c.preset == "Even CCH" and p.cycle == 15 and p.offsets[5] == 12)
    c.style = "Staggered CCH"
    assert(E.parse(c).c.preset == "Staggered CCH")
    c.style = "Call relay"
    assert(E.parse(c).relay and not E.parse(c).timed)
end)

test("no downtime uses cast plus the longer lockout and a single buffer per lap", function()
    local c = draft("No downtime CCH")
    local p = assert(E.parse(c))
    assert(p.cycle == 12.5 and p.warning and p.c.interval == 2.5 and p.offsets[5] == 10)
    c.cast, c.recovery, c.recast, c.buffer = "8.5", "2", "3.75", "0.25"
    p = assert(E.parse(c))
    assert(p.cycle == 12.5 and p.c.recast == 3.75 and p.c.buffer == 0.25)
    c.recovery, c.recast = 3.75, 0
    assert(E.parse(c).cycle == 12.5)
    c.buffer = 0.5
    assert(E.parse(c).cycle == 12.75)
    c.recovery, c.buffer = "2.007", "0.0001"
    p = assert(E.parse(c))
    assert(p.cycle == 10.508 and p.c.buffer == 0.001)
    assert(E.parse(p.c).cycle == p.cycle)
end)

test("integer millisecond boundaries avoid drift even on uneven divisions", function()
    local c = draft("No downtime CCH",{order="Liora, Aldren, Mira"})
    local p = assert(E.parse(c))
    assert(p.offsets[2] == 4.167 and p.offsets[3] == 8.334)
    assert(p.gaps[1] == 4.167 and p.gaps[2] == 4.167 and p.gaps[3] == 4.166)
    assert(E.parse(p.c).tag == p.tag)
    local order = {}
    for i=1,25 do
        order[i] = string.char(64+i)
        if i > 1 then
            local schedule = assert(P.schedule(c,order))
            local sum = 0
            for j,gap in ipairs(schedule.gaps) do
                assert(schedule.offsets[j] == math.ceil(12500*(j-1)/i)/1000)
                assert(gap >= 0.5)
                sum = sum + math.floor(gap * 1000 + 0.5)
            end
            assert(sum == 12500)
        end
    end
    order[26] = "Z"
    assert(not P.schedule(c,order))
end)

test("invalid or unrepresentable readiness timing fails before installation", function()
    for _,bad in ipairs({
        {cast=0}, {cast=math.huge}, {cast="bad"}, {recast=-1}, {buffer=-0.2}, {recovery=61},
        {recovery=0/0}, {cast=1,recovery=0}, {cast=60,recovery=60,buffer=1,order="Liora, Mira"}
    }) do assert(not E.parse(draft("No downtime CCH",bad))) end
end)

test("zero only changes the cue and downtime never silently changes spacing", function()
    local c=draft("No downtime CCH")
    local e,h=fixture("Liora",c)
    local second,out=fixture("Aldren",c)
    local backup,b=fixture("Brom",c)
    start(E,{e,h.calls},{second,out.calls},{backup,b.calls})
    h.time = 2500
    assert(e.snapshot().mode == "Missed")
    h.time = 60000
    assert(e.snapshot().active == "Liora" and #h.calls == 0 and #h.casts == 0)
    second.act("status","Aldren","Break")
    e.receive("Aldren","Raid",out.calls[1]:sub(7))
    e.act("heal",e.draft("heal").token)
    local s = e.snapshot()
    assert(s.mode == "Paused" and s.blocked and s.cycle == 12.5 and #s.order == 5)
    assert(#h.casts == 1 and h.calls[1]:find("Aldren next",1,true))
    e.act("cover")
    backup.receive("Liora","Raid",h.calls[1]:sub(7))
    backup.receive("Liora","Raid",h.calls[2]:sub(7))
    backup.act("acceptCover",backup.snapshot().pendingCover.id)
    e.receive("Brom","Raid",b.calls[1]:sub(7))
    assert(e.snapshot().active == "Brom" and #h.casts == 1)
end)

test("staggered spacing includes the final wrap and rejects malformed lists", function()
    local c = draft("Staggered CCH")
    local p = assert(E.parse(c))
    assert(p.offsets[2] ~= p.offsets[3]/2)
    c.gaps = "1.25, 3, 4.5, 2, 3.25"
    p = assert(E.parse(c))
    assert(p.offsets[5] == 10.75 and p.cycle == 14 and E.parse(p.c).tag == p.tag)
    c.gaps = ""
    assert(E.parse(c).cycle == 15)
    for _,bad in ipairs({"1,2", "1,2,3,4,0", "1,2,3,4,61", "bad,2,3,4,5"}) do
        c.gaps = bad
        assert(not E.parse(c))
    end
end)

test("paired chains have independent successors and preserve the shared roster", function()
    local c = draft("Paired CCH",{channel="Tell next",lane="2.0"})
    local a = assert(E.parse(c,"liora"))
    local b = assert(E.parse(c,"Aldren"))
    assert(a.lane == 1 and a.cycle == 15 and table.concat(a.order,",") == "Liora,Mira,Nysera")
    assert(b.lane == 2 and b.cycle == 10 and table.concat(b.order,",") == "Aldren,Caelis")
    assert(not a.warning and b.warning:find("example"))
    assert(a.c.order == c.order and b.c.order == c.order and a.c.lane == 2 and #a.members == 5)
    assert(a.tag ~= b.tag and E.parse(c,"Brom").tag == b.tag and E.parse(c,"Mira").tag == a.tag)
    assert(fixture("Liora",c).draft("heal").chat:match("^/tell Mira "))
    assert(fixture("Caelis",c).draft("heal").chat:match("^/tell Aldren "))
    assert(not E.parse(draft("Paired CCH",{lane=3})))
    assert(not E.parse(draft("Paired CCH",{order="Liora, Aldren, Mira"})))
end)

test("short Complete Heal cycles warn without affecting other styles", function()
    local p = assert(E.parse(draft("Even CCH",{order="A, B, C",cast="discarded"})))
    assert(p.warning and p.cycle == 9)
    p.c.spell = "Remedy"
    assert(not E.parse(p.c).warning)
    p.c.style = "Call relay"
    p.c.spell = "Complete Heal"
    assert(not E.parse(p.c).warning)
end)

test("alternating targets carry through previews, coverage and wraparound", function()
    local c = draft("Alternating tanks",{second="Wren",order="Liora, Aldren, Mira, Caelis"})
    local p = assert(E.parse(c))
    assert(table.concat(p.targets,",") == "Thorne,Wren,Thorne,Wren")
    local d = fixture("Caelis",c).draft("heal")
    assert(d.effect:find("Wren") and d.chat:find("Wren") and d.chat:find("Liora next"))
    local e,h = fixture("Brom",c)
    local lead,out=fixture("Liora",c)
    start(E,{lead,out.calls},{e,h.calls})
    e.act("jump",4)
    lead.act("jump",4)
    lead.act("cover")
    e.receive("Liora","Raid",out.calls[1]:sub(7))
    e.act("acceptCover",e.snapshot().pendingCover.id)
    assert(e.snapshot().tank == "Wren" and #h.casts == 0)
    e.act("heal",e.draft("heal").token)
    assert(h.casts[1] == "Wren" and h.calls[2]:find("Wren") and e.snapshot().tank == "Thorne")
    for _,bad in ipairs({"", "tHoRne", "Wren /say", string.rep("a",33)}) do
        c.second = bad
        assert(not E.parse(c))
    end
    assert(not E.parse(draft("Alternating tanks",{second="Wren"})))
end)

print(count.." preset checks passed")
